import Foundation

struct BookSearchResult {
    let books: [Book]
    let infoNotice: String?
}

private actor BookSynopsisCache {
    static let shared = BookSynopsisCache()
    private var storage: [String: String] = [:]

    func value(for key: String) -> String? {
        storage[key]
    }

    func set(_ value: String, for key: String) {
        storage[key] = value
    }
}

// MARK: - Open Library API Service
class OpenLibraryService {
    private static let searchFields = "key,title,author_name,isbn,cover_i,number_of_pages_median"

    static func normalizeISBN(_ raw: String) -> String {
        raw.replacingOccurrences(of: "-", with: "")
            .replacingOccurrences(of: " ", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func isISBNQuery(_ raw: String) -> Bool {
        let clean = normalizeISBN(raw).uppercased()
        if clean.count == 13 && clean.allSatisfy(\.isNumber) {
            return true
        }
        if clean.count == 10 {
            let prefix = clean.prefix(9)
            let last = clean.last!
            return prefix.allSatisfy(\.isNumber) && (last.isNumber || last == "X")
        }
        return false
    }

    func fetchBookBy(
        isbn: String,
        onStatusChange: (@MainActor @Sendable (String) -> Void)? = nil
    ) async throws -> Book? {
        let cleanISBN = Self.normalizeISBN(isbn)
        guard !cleanISBN.isEmpty else { return nil }

        await onStatusChange?("A pesquisar na Open Library...")
        if let olBook = await fetchBookFromOpenLibrary(isbn: cleanISBN) {
            return olBook
        }

        return await fetchBookFromBNP(isbn: cleanISBN, onStatusChange: onStatusChange)
    }

    private func fetchBookFromOpenLibrary(isbn cleanISBN: String) async -> Book? {
        // 1. Open Library bibkeys endpoint
        let urlString = "https://openlibrary.org/api/books?bibkeys=ISBN:\(cleanISBN)&format=json&jscmd=data"
        if let url = URL(string: urlString),
           let (data, response) = try? await URLSession.shared.data(from: url),
           let httpResponse = response as? HTTPURLResponse,
           (200..<300).contains(httpResponse.statusCode),
           let json = try? JSONSerialization.jsonObject(with: data, options: []) as? [String: Any],
           let bookData = json["ISBN:\(cleanISBN)"] as? [String: Any] {
            let title = bookData["title"] as? String ?? "Título Desconhecido"
            var authorsList: [String] = []
            if let authorsMap = bookData["authors"] as? [[String: Any]] {
                authorsList = authorsMap.compactMap { $0["name"] as? String }
            }

            var coverURL: URL? = nil
            if let coverMap = bookData["cover"] as? [String: Any],
               let mediumCover = coverMap["medium"] as? String {
                coverURL = URL(string: mediumCover)
            }

            let totalPages = (bookData["number_of_pages"] as? Int).flatMap { $0 > 0 ? $0 : nil }
            return Book(id: cleanISBN, title: title, authors: authorsList, isbn: cleanISBN, coverURL: coverURL, source: "Open Library", totalPages: totalPages)
        }

        // 2. Open Library direct Edition endpoint (/isbn/{isbn}.json)
        if let encodedISBN = cleanISBN.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed),
           let editionURL = URL(string: "https://openlibrary.org/isbn/\(encodedISBN).json"),
           let (data, response) = try? await URLSession.shared.data(from: editionURL),
           let httpResponse = response as? HTTPURLResponse,
           (200..<300).contains(httpResponse.statusCode),
           let parsed = Self.parseEditionJSON(from: data, isbn: cleanISBN) {
            var resolvedAuthors = parsed.authors
            if resolvedAuthors.isEmpty, !parsed.authorKeys.isEmpty {
                resolvedAuthors = await fetchAuthorNames(for: parsed.authorKeys)
            }
            return Book(
                id: parsed.book.id,
                title: parsed.book.title,
                authors: resolvedAuthors.isEmpty ? ["Autor Desconhecido"] : resolvedAuthors,
                isbn: parsed.book.isbn,
                coverURL: parsed.book.coverURL,
                source: "Open Library",
                totalPages: parsed.book.totalPages
            )
        }

        // 3. Open Library search.json?isbn=...
        if let encodedISBN = cleanISBN.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
           let searchURL = URL(string: "https://openlibrary.org/search.json?isbn=\(encodedISBN)&limit=5&fields=\(Self.searchFields)"),
           let (data, response) = try? await URLSession.shared.data(from: searchURL),
           let httpResponse = response as? HTTPURLResponse,
           (200..<300).contains(httpResponse.statusCode),
           let firstMatch = (try? Self.parseSearchDocs(from: data))?.first {
            return firstMatch
        }

        // 4. Open Library search.json?q=...
        if let encodedISBN = cleanISBN.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
           let fallbackURL = URL(string: "https://openlibrary.org/search.json?q=\(encodedISBN)&limit=5&fields=\(Self.searchFields)"),
           let (data, response) = try? await URLSession.shared.data(from: fallbackURL),
           let httpResponse = response as? HTTPURLResponse,
           (200..<300).contains(httpResponse.statusCode),
           let firstMatch = (try? Self.parseSearchDocs(from: data))?.first {
            return firstMatch
        }

        return nil
    }

    func searchBooks(query: String) async throws -> [Book] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }

        let olResults = try await searchOpenLibrary(query: trimmed)
        if !olResults.isEmpty {
            return olResults
        }

        if Self.isISBNQuery(trimmed) {
            if let bnpBook = await fetchBookFromBNP(isbn: Self.normalizeISBN(trimmed)) {
                return [bnpBook]
            }
            return []
        }

        return []
    }

    private func searchOpenLibrary(query trimmed: String) async throws -> [Book] {
        if Self.isISBNQuery(trimmed) {
            let cleanISBN = Self.normalizeISBN(trimmed)
            var results: [Book] = []
            var seenIDs = Set<String>()

            if let primary = await fetchBookFromOpenLibrary(isbn: cleanISBN) {
                results.append(primary)
                seenIDs.insert(primary.id)
            }

            if let encoded = cleanISBN.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) {
                if let url = URL(string: "https://openlibrary.org/search.json?isbn=\(encoded)&limit=10&fields=\(Self.searchFields)"),
                   let (data, response) = try? await URLSession.shared.data(from: url),
                   let httpResponse = response as? HTTPURLResponse,
                   (200..<300).contains(httpResponse.statusCode),
                   let olBooks = try? Self.parseSearchDocs(from: data) {
                    for book in olBooks where !seenIDs.contains(book.id) {
                        results.append(book)
                        seenIDs.insert(book.id)
                    }
                }

                if results.isEmpty,
                   let fallbackURL = URL(string: "https://openlibrary.org/search.json?q=\(encoded)&limit=10&fields=\(Self.searchFields)"),
                   let (data, response) = try? await URLSession.shared.data(from: fallbackURL),
                   let httpResponse = response as? HTTPURLResponse,
                   (200..<300).contains(httpResponse.statusCode),
                   let olBooks = try? Self.parseSearchDocs(from: data) {
                    for book in olBooks where !seenIDs.contains(book.id) {
                        results.append(book)
                        seenIDs.insert(book.id)
                    }
                }
            }

            return results
        }

        guard let encodedQuery = trimmed.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
              let url = URL(string: "https://openlibrary.org/search.json?q=\(encodedQuery)&limit=15&fields=\(Self.searchFields)") else {
            return []
        }

        let (data, response) = try await URLSession.shared.data(from: url)
        if let httpResponse = response as? HTTPURLResponse,
           !(200..<300).contains(httpResponse.statusCode) {
            throw URLError(.badServerResponse)
        }

        return try Self.parseSearchDocs(from: data)
    }

    func searchBooksWithNotice(
        query: String,
        onStatusChange: (@MainActor @Sendable (String) -> Void)? = nil
    ) async throws -> BookSearchResult {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return BookSearchResult(books: [], infoNotice: nil)
        }

        await onStatusChange?("A pesquisar na Open Library...")
        let olResults = try await searchOpenLibrary(query: trimmed)
        if !olResults.isEmpty {
            return BookSearchResult(books: olResults, infoNotice: nil)
        }

        if Self.isISBNQuery(trimmed) {
            let cleanISBN = Self.normalizeISBN(trimmed)
            if let bnpBook = await fetchBookFromBNP(isbn: cleanISBN, onStatusChange: onStatusChange) {
                return BookSearchResult(
                    books: [bnpBook],
                    infoNotice: "Livro encontrado na Biblioteca Nacional de Portugal (edição não disponível na Open Library)."
                )
            }
            return BookSearchResult(
                books: [],
                infoNotice: "Este ISBN (\(cleanISBN)) não foi encontrado na Open Library nem na Biblioteca Nacional de Portugal. Pesquisa pelo título ou autor do livro."
            )
        }

        return BookSearchResult(books: [], infoNotice: nil)
    }

    // MARK: - Biblioteca Nacional de Portugal (BNP / PORBASE) Fallback API

    private func fetchBookFromBNP(
        isbn cleanISBN: String,
        onStatusChange: (@MainActor @Sendable (String) -> Void)? = nil
    ) async -> Book? {
        guard let encoded = cleanISBN.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) else {
            return nil
        }

        let sources: [(url: String, name: String)] = [
            ("https://urn.bnportugal.gov.pt/isbn/dc/xml?id=\(encoded)", "Biblioteca Nacional de Portugal"),
            ("http://urn.porbase.org/isbn/dc/xml?id=\(encoded)", "PORBASE")
        ]

        for entry in sources {
            await onStatusChange?("A pesquisar na \(entry.name)...")
            guard let url = URL(string: entry.url),
                  let (data, response) = try? await URLSession.shared.data(from: url),
                  let httpResponse = response as? HTTPURLResponse,
                  (200..<300).contains(httpResponse.statusCode),
                  let book = Self.parseBNPDublinCoreXML(from: data, isbn: cleanISBN, source: entry.name) else {
                continue
            }
            return book
        }

        return nil
    }

    func fetchTotalPages(for book: Book) async -> Int? {
        if let existing = book.totalPages, existing > 0 {
            return existing
        }

        let cleanISBN = Self.normalizeISBN(book.isbn)
        if !cleanISBN.isEmpty,
           let fetched = try? await fetchBookBy(isbn: cleanISBN),
           let pages = fetched.totalPages, pages > 0 {
            return pages
        }

        let trimmedTitle = book.title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedTitle.isEmpty else { return nil }

        let query: String
        if let firstAuthor = book.authors.first?.trimmingCharacters(in: .whitespacesAndNewlines),
           !firstAuthor.isEmpty,
           firstAuthor.caseInsensitiveCompare("Autor Desconhecido") != .orderedSame {
            query = "\(trimmedTitle) \(firstAuthor)"
        } else {
            query = trimmedTitle
        }

        if let matches = try? await searchBooks(query: query) {
            return matches.compactMap(\.totalPages).first(where: { $0 > 0 })
        }

        return nil
    }

    func fetchSynopsis(for book: Book) async -> String? {
        let cleanISBN = Self.normalizeISBN(book.isbn)
        let cacheKey = cleanISBN.isEmpty ? book.id : cleanISBN
        if let cached = await BookSynopsisCache.shared.value(for: cacheKey) {
            return cached
        }

        var resolved: String? = nil

        // 1. If book.id is an Open Library work key (e.g. "/works/OL45804W" or "OL45804W"), query it directly.
        if book.id.hasPrefix("/works/") {
            resolved = await fetchWorkDescription(workKey: book.id)
        } else if book.id.hasPrefix("OL") && book.id.hasSuffix("W") {
            resolved = await fetchWorkDescription(workKey: "/works/\(book.id)")
        }

        // 2. Try Open Library Edition endpoint by ISBN, preferring its linked work description.
        if resolved == nil,
           !cleanISBN.isEmpty,
           let encodedISBN = cleanISBN.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed),
           let editionURL = URL(string: "https://openlibrary.org/isbn/\(encodedISBN).json"),
           let (data, response) = try? await URLSession.shared.data(from: editionURL),
           let httpResponse = response as? HTTPURLResponse,
           (200..<300).contains(httpResponse.statusCode),
           let json = try? JSONSerialization.jsonObject(with: data, options: []) as? [String: Any] {
            if let workKey = (json["works"] as? [[String: Any]])?.first?["key"] as? String {
                resolved = await fetchWorkDescription(workKey: workKey)
            }
            if resolved == nil {
                resolved = Self.extractDescription(from: json)
            }
        }

        // 3. Fallback: search Open Library by title (+ first author), then title alone.
        if resolved == nil {
            let trimmedTitle = book.title.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmedTitle.isEmpty {
                let firstAuthor = book.authors.first?.trimmingCharacters(in: .whitespacesAndNewlines)
                let hasValidAuthor = firstAuthor.map {
                    !$0.isEmpty && $0.caseInsensitiveCompare("Autor Desconhecido") != .orderedSame
                } ?? false

                if hasValidAuthor, let firstAuthor {
                    resolved = await searchWorkDescription(query: "\(trimmedTitle) \(firstAuthor)")
                }
                if resolved == nil {
                    resolved = await searchWorkDescription(query: trimmedTitle)
                }
            }
        }

        if let resolved {
            await BookSynopsisCache.shared.set(resolved, for: cacheKey)
        }
        return resolved
    }

    private func searchWorkDescription(query: String) async -> String? {
        guard let encodedQuery = query.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
              let searchURL = URL(string: "https://openlibrary.org/search.json?q=\(encodedQuery)&limit=3&fields=key"),
              let (data, response) = try? await URLSession.shared.data(from: searchURL),
              let httpResponse = response as? HTTPURLResponse,
              (200..<300).contains(httpResponse.statusCode),
              let json = try? JSONSerialization.jsonObject(with: data, options: []) as? [String: Any],
              let docs = json["docs"] as? [[String: Any]] else {
            return nil
        }
        for doc in docs {
            if let workKey = doc["key"] as? String, workKey.hasPrefix("/works/"),
               let desc = await fetchWorkDescription(workKey: workKey) {
                return desc
            }
        }
        return nil
    }

    private func fetchWorkDescription(workKey: String) async -> String? {
        let trimmed = workKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let normalizedKey = trimmed.hasPrefix("/") ? trimmed : "/\(trimmed)"
        guard let url = URL(string: "https://openlibrary.org\(normalizedKey).json"),
              let (data, response) = try? await URLSession.shared.data(from: url),
              let httpResponse = response as? HTTPURLResponse,
              (200..<300).contains(httpResponse.statusCode),
              let json = try? JSONSerialization.jsonObject(with: data, options: []) as? [String: Any] else {
            return nil
        }
        return Self.extractDescription(from: json)
    }

    static func extractDescription(from json: [String: Any]) -> String? {
        let rawDescription: String?
        if let stringDesc = json["description"] as? String {
            rawDescription = stringDesc
        } else if let dictDesc = json["description"] as? [String: Any],
                  let valueDesc = dictDesc["value"] as? String {
            rawDescription = valueDesc
        } else {
            rawDescription = nil
        }

        guard let raw = rawDescription else { return nil }

        let withoutMarkdownLinks = raw.replacingOccurrences(
            of: #"\[([^\]]+)\]\([^\)]+\)"#,
            with: "$1",
            options: .regularExpression
        )
        let unixNewlines = withoutMarkdownLinks
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
        let normalizedNewlines = unixNewlines.replacingOccurrences(
            of: #"\n{3,}"#,
            with: "\n\n",
            options: .regularExpression
        )
        let cleaned = normalizedNewlines.trimmingCharacters(in: .whitespacesAndNewlines)
        return cleaned.isEmpty ? nil : cleaned
    }

    static func parseBNPDublinCoreXML(
        from data: Data,
        isbn: String,
        source: String = "Biblioteca Nacional de Portugal"
    ) -> Book? {
        let rawString = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1) ?? ""
        let sanitizedXML = rawString.replacingOccurrences(
            of: "&#x[89a-fA-F][0-9a-fA-F];|&#(12[89]|1[34][0-9]|15[0-9]);",
            with: "",
            options: .regularExpression
        )
        let parserData = sanitizedXML.data(using: .utf8) ?? data

        let delegate = BNPDublinCoreXMLParser()
        let parser = XMLParser(data: parserData)
        parser.delegate = delegate
        let ok = parser.parse()
        guard ok, !delegate.hasError, let rawTitle = delegate.titles.first else {
            return nil
        }

        let filteredScalars = rawTitle.unicodeScalars.filter { scalar in
            !(0x0080...0x009F).contains(scalar.value)
        }
        var cleanedTitle = String(String.UnicodeScalarView(filteredScalars))
            .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if cleanedTitle.hasSuffix("/") {
            cleanedTitle = String(cleanedTitle.dropLast()).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        guard !cleanedTitle.isEmpty else { return nil }

        let cleanedCreators = delegate.creators.map { creator in
            creator
                .replacingOccurrences(of: #",\s*\d{4}-\d{0,4}$"#, with: "", options: .regularExpression)
                .trimmingCharacters(in: .whitespacesAndNewlines)
        }.filter { !$0.isEmpty }

        let authors = cleanedCreators.isEmpty ? ["Autor Desconhecido"] : cleanedCreators
        let coverURL = delegate.coverURLString.flatMap { URL(string: $0) }
        let totalPages = Self.parsePageCount(from: delegate.formats)
        return Book(id: isbn, title: cleanedTitle, authors: authors, isbn: isbn, coverURL: coverURL, source: source, totalPages: totalPages)
    }

    static func parsePageCount(from formats: [String]) -> Int? {
        let pattern = #"(\d+)\s*(?:,\s*\[\d+\]\s*)?p(?:\.|ágs?\.?|áginas?)?(?:\s|,|$)"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else {
            return nil
        }
        for format in formats {
            let range = NSRange(format.startIndex..<format.endIndex, in: format)
            if let match = regex.firstMatch(in: format, options: [], range: range),
               let numRange = Range(match.range(at: 1), in: format),
               let pages = Int(format[numRange]),
               (1...20000).contains(pages) {
                return pages
            }
        }
        return nil
    }

    static func parseEditionJSON(from data: Data, isbn: String) -> (book: Book, authors: [String], authorKeys: [String])? {
        guard let json = try? JSONSerialization.jsonObject(with: data, options: []) as? [String: Any],
              let title = json["title"] as? String,
              !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return nil
        }

        var authors: [String] = []
        if let byStatement = json["by_statement"] as? String,
           !byStatement.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            authors = [byStatement.trimmingCharacters(in: .whitespacesAndNewlines)]
        }

        var authorKeys: [String] = []
        if let authorRefs = json["authors"] as? [[String: Any]] {
            authorKeys = authorRefs.compactMap { $0["key"] as? String }
        }

        var coverURL: URL? = nil
        if let covers = json["covers"] as? [Int], let firstCover = covers.first, firstCover > 0 {
            coverURL = URL(string: "https://covers.openlibrary.org/b/id/\(firstCover)-M.jpg")
        }

        let totalPages = (json["number_of_pages"] as? Int).flatMap { $0 > 0 ? $0 : nil }
        let book = Book(id: isbn, title: title, authors: authors, isbn: isbn, coverURL: coverURL, source: "Open Library", totalPages: totalPages)
        return (book, authors, authorKeys)
    }

    private func fetchAuthorNames(for keys: [String]) async -> [String] {
        var names: [String] = []
        for key in keys.prefix(3) {
            guard let url = URL(string: "https://openlibrary.org\(key).json"),
                  let (data, response) = try? await URLSession.shared.data(from: url),
                  let httpResponse = response as? HTTPURLResponse,
                  (200..<300).contains(httpResponse.statusCode),
                  let json = try? JSONSerialization.jsonObject(with: data, options: []) as? [String: Any],
                  let name = json["name"] as? String,
                  !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                continue
            }
            names.append(name)
        }
        return names
    }

    func searchBooksBySubject(_ subject: String) async throws -> [Book] {
        let trimmed = subject.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              let encodedSubject = trimmed.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
              let url = URL(string: "https://openlibrary.org/search.json?subject=\(encodedSubject)&limit=15&fields=\(Self.searchFields)") else {
            return []
        }

        let (data, response) = try await URLSession.shared.data(from: url)
        if let httpResponse = response as? HTTPURLResponse,
           !(200..<300).contains(httpResponse.statusCode) {
            throw URLError(.badServerResponse)
        }

        return try Self.parseSearchDocs(from: data)
    }

    func fetchSubjects(for book: Book) async -> [String] {
        let query: String
        if !book.isbn.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            query = Self.normalizeISBN(book.isbn)
        } else if let firstAuthor = book.authors.first,
                  !firstAuthor.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                  firstAuthor.caseInsensitiveCompare("Autor Desconhecido") != .orderedSame {
            query = "\(book.title) \(firstAuthor)"
        } else {
            query = book.title
        }

        guard !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              let encodedQuery = query.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
              let url = URL(string: "https://openlibrary.org/search.json?q=\(encodedQuery)&limit=1&fields=subject") else {
            return []
        }

        do {
            let (data, response) = try await URLSession.shared.data(from: url)
            if let httpResponse = response as? HTTPURLResponse,
               !(200..<300).contains(httpResponse.statusCode) {
                return []
            }
            guard let json = try JSONSerialization.jsonObject(with: data, options: []) as? [String: Any],
                  let docs = json["docs"] as? [[String: Any]],
                  let rawSubjects = docs.first?["subject"] as? [String] else {
                return []
            }

            let noisyTags = [
                "accessible book", "protected daisy", "in library", "lending library",
                "overdrive", "internet archive", "large type", "nyt:", "open library",
                "reading level", "fictional", "award", "bestseller", "new york times",
                "translations", "adaptations", "juvenile"
            ]

            var cleaned: [String] = []
            var seen = Set<String>()
            for subject in rawSubjects {
                let trimmed = subject.trimmingCharacters(in: .whitespacesAndNewlines)
                let lower = trimmed.lowercased()
                guard trimmed.count >= 4,
                      trimmed.count <= 28,
                      !lower.contains(":"),
                      trimmed.rangeOfCharacter(from: .decimalDigits) == nil,
                      !noisyTags.contains(where: { lower.contains($0) }),
                      !seen.contains(lower) else {
                    continue
                }
                seen.insert(lower)
                cleaned.append(trimmed)
                if cleaned.count >= 4 { break }
            }
            return cleaned
        } catch {
            return []
        }
    }

    private static func parseSearchDocs(from data: Data) throws -> [Book] {
        if let json = try JSONSerialization.jsonObject(with: data, options: []) as? [String: Any],
           let docs = json["docs"] as? [[String: Any]] {

            return docs.compactMap { doc in
                let title = doc["title"] as? String ?? "Título Desconhecido"
                let authors = doc["author_name"] as? [String] ?? ["Autor Desconhecido"]
                let isbns = doc["isbn"] as? [String] ?? []
                let workKey = (doc["key"] as? String)?.replacingOccurrences(of: "/works/", with: "")
                let firstIsbn = isbns.first ?? workKey ?? UUID().uuidString

                var coverURL: URL? = nil
                if let coverId = doc["cover_i"] as? Int {
                    coverURL = URL(string: "https://covers.openlibrary.org/b/id/\(coverId)-M.jpg")
                }

                let totalPages = (doc["number_of_pages_median"] as? Int).flatMap { $0 > 0 ? $0 : nil }
                return Book(id: firstIsbn, title: title, authors: authors, isbn: isbns.first ?? "", coverURL: coverURL, source: "Open Library", totalPages: totalPages)
            }
        }
        return []
    }
}

private final class BNPDublinCoreXMLParser: NSObject, XMLParserDelegate {
    var titles: [String] = []
    var creators: [String] = []
    var formats: [String] = []
    var coverURLString: String? = nil
    var hasError = false

    private var currentElement = ""
    private var currentText = ""

    private static func localName(_ elementName: String) -> String {
        (elementName.split(separator: ":").last.map(String.init) ?? elementName).lowercased()
    }

    func parser(
        _ parser: XMLParser,
        didStartElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?,
        attributes attributeDict: [String: String] = [:]
    ) {
        let name = Self.localName(elementName)
        if name == "error" {
            hasError = true
        }
        currentElement = name
        currentText = ""
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        currentText += string
    }

    func parser(
        _ parser: XMLParser,
        didEndElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?
    ) {
        let name = Self.localName(elementName)
        let trimmed = currentText.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty {
            if name == "title" {
                titles.append(trimmed)
            } else if name == "creator" {
                let alreadyExists = creators.contains { $0.caseInsensitiveCompare(trimmed) == .orderedSame }
                if !alreadyExists {
                    creators.append(trimmed)
                }
            } else if name == "format" {
                formats.append(trimmed)
            } else if name == "identifier", coverURLString == nil {
                let lower = trimmed.lowercased()
                if lower.hasPrefix("http"), lower.contains("imagesbn") || lower.contains("winlibimg") {
                    coverURLString = trimmed
                }
            }
        }
        currentElement = ""
        currentText = ""
    }
}
