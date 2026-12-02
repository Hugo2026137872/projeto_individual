import Foundation

struct BookSearchResult {
    let books: [Book]
    let infoNotice: String?
}

// MARK: - Open Library API Service
class OpenLibraryService {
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

    func fetchBookBy(isbn: String) async throws -> Book? {
        let cleanISBN = Self.normalizeISBN(isbn)
        guard !cleanISBN.isEmpty else { return nil }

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

            return Book(id: cleanISBN, title: title, authors: authorsList, isbn: cleanISBN, coverURL: coverURL)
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
                coverURL: parsed.book.coverURL
            )
        }

        // 3. Open Library search.json?isbn=...
        if let encodedISBN = cleanISBN.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
           let searchURL = URL(string: "https://openlibrary.org/search.json?isbn=\(encodedISBN)&limit=5"),
           let (data, response) = try? await URLSession.shared.data(from: searchURL),
           let httpResponse = response as? HTTPURLResponse,
           (200..<300).contains(httpResponse.statusCode),
           let firstMatch = (try? Self.parseSearchDocs(from: data))?.first {
            return firstMatch
        }

        // 4. Open Library search.json?q=...
        if let encodedISBN = cleanISBN.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
           let fallbackURL = URL(string: "https://openlibrary.org/search.json?q=\(encodedISBN)&limit=5"),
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

        if Self.isISBNQuery(trimmed) {
            let cleanISBN = Self.normalizeISBN(trimmed)
            var results: [Book] = []
            var seenIDs = Set<String>()

            if let primary = try? await fetchBookBy(isbn: cleanISBN) {
                results.append(primary)
                seenIDs.insert(primary.id)
            }

            if let encoded = cleanISBN.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) {
                if let url = URL(string: "https://openlibrary.org/search.json?isbn=\(encoded)&limit=10"),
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
                   let fallbackURL = URL(string: "https://openlibrary.org/search.json?q=\(encoded)&limit=10"),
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
              let url = URL(string: "https://openlibrary.org/search.json?q=\(encodedQuery)&limit=15") else {
            return []
        }

        let (data, response) = try await URLSession.shared.data(from: url)
        if let httpResponse = response as? HTTPURLResponse,
           !(200..<300).contains(httpResponse.statusCode) {
            throw URLError(.badServerResponse)
        }

        return try Self.parseSearchDocs(from: data)
    }

    func searchBooksWithNotice(query: String) async throws -> BookSearchResult {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return BookSearchResult(books: [], infoNotice: nil)
        }

        let directResults = try await searchBooks(query: trimmed)
        if !directResults.isEmpty || !Self.isISBNQuery(trimmed) {
            return BookSearchResult(books: directResults, infoNotice: nil)
        }

        let cleanISBN = Self.normalizeISBN(trimmed)
        return await resolveAlternativeEditions(forISBN: cleanISBN)
    }

    static func parseISBNMetadataJSON(from rawText: String) -> (originalTitle: String, localTitle: String, author: String)? {
        let clean = rawText
            .replacingOccurrences(of: "```json", with: "")
            .replacingOccurrences(of: "```", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)

        let jsonString: String
        if let start = clean.firstIndex(of: "{"),
           let end = clean.lastIndex(of: "}"),
           start <= end {
            jsonString = String(clean[start...end])
        } else {
            jsonString = clean
        }

        guard let data = jsonString.data(using: .utf8),
              let dict = try? JSONSerialization.jsonObject(with: data, options: []) as? [String: Any] else {
            return nil
        }

        let originalTitle = (dict["originalTitle"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let localTitle = (dict["localTitle"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let author = (dict["author"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)

        guard !originalTitle.isEmpty || !localTitle.isEmpty else {
            return nil
        }
        return (originalTitle, localTitle, author)
    }

    private func resolveAlternativeEditions(forISBN cleanISBN: String) async -> BookSearchResult {
        var metadata: (originalTitle: String, localTitle: String, author: String)? = nil

        if GeminiConfig.hasAPIKey {
            metadata = await resolveISBNMetadataWithGemini(isbn: cleanISBN)
        }
        if metadata == nil {
            metadata = await resolveISBNMetadataWithWikidata(isbn: cleanISBN)
        }

        guard let metadata else {
            return BookSearchResult(books: [], infoNotice: nil)
        }

        let primaryTitle = !metadata.originalTitle.isEmpty ? metadata.originalTitle : metadata.localTitle
        var queries: [String] = []
        if !primaryTitle.isEmpty && !metadata.author.isEmpty {
            queries.append("\(primaryTitle) \(metadata.author)")
        }
        if !primaryTitle.isEmpty {
            queries.append(primaryTitle)
        }
        if !metadata.localTitle.isEmpty && metadata.localTitle.caseInsensitiveCompare(primaryTitle) != .orderedSame {
            queries.append(metadata.localTitle)
        }

        for q in queries {
            if let books = try? await searchBooks(query: q), !books.isEmpty {
                let notice = "Edição deste ISBN não encontrada na Open Library. A mostrar versões disponíveis de '\(primaryTitle)' noutros idiomas."
                return BookSearchResult(books: books, infoNotice: notice)
            }
        }

        return BookSearchResult(books: [], infoNotice: nil)
    }

    private func resolveISBNMetadataWithGemini(isbn: String) async -> (originalTitle: String, localTitle: String, author: String)? {
        let model = GeminiConfig.modelName
        let encodedModel = model.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? GeminiConfig.defaultModelName
        guard let url = URL(string: "https://generativelanguage.googleapis.com/v1beta/models/\(encodedModel):generateContent") else {
            return nil
        }

        let prompt = """
        Identify the book with ISBN \(isbn).
        If you are confident about this ISBN, reply ONLY with valid JSON:
        {"originalTitle": "original title (prefer English or original publication language)", "localTitle": "local/Portuguese title if applicable", "author": "primary author name"}
        If you do not know this ISBN with confidence, reply with:
        {"originalTitle": "", "localTitle": "", "author": ""}
        """

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 15
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(GeminiConfig.apiKey, forHTTPHeaderField: "x-goog-api-key")

        let payload: [String: Any] = [
            "contents": [["parts": [["text": prompt]]]],
            "generationConfig": ["responseMimeType": "application/json", "temperature": 0.1]
        ]

        guard let body = try? JSONSerialization.data(withJSONObject: payload) else { return nil }
        request.httpBody = body

        guard let (data, response) = try? await URLSession.shared.data(for: request),
              let httpResponse = response as? HTTPURLResponse,
              (200..<300).contains(httpResponse.statusCode),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let candidates = json["candidates"] as? [[String: Any]],
              let content = candidates.first?["content"] as? [String: Any],
              let parts = content["parts"] as? [[String: Any]],
              let text = parts.first?["text"] as? String else {
            return nil
        }

        return Self.parseISBNMetadataJSON(from: text)
    }

    private func resolveISBNMetadataWithWikidata(isbn: String) async -> (originalTitle: String, localTitle: String, author: String)? {
        guard let encoded = isbn.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
              let searchURL = URL(string: "https://www.wikidata.org/w/api.php?action=query&list=search&srsearch=\(encoded)&format=json&srlimit=3"),
              let (data, response) = try? await URLSession.shared.data(from: searchURL),
              let httpResponse = response as? HTTPURLResponse,
              (200..<300).contains(httpResponse.statusCode),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let queryObj = json["query"] as? [String: Any],
              let searchResults = queryObj["search"] as? [[String: Any]],
              let entityId = searchResults.first?["title"] as? String,
              let entityURL = URL(string: "https://www.wikidata.org/wiki/Special:EntityData/\(entityId).json"),
              let (entityData, entityResponse) = try? await URLSession.shared.data(from: entityURL),
              let entityHTTP = entityResponse as? HTTPURLResponse,
              (200..<300).contains(entityHTTP.statusCode),
              let entityJSON = try? JSONSerialization.jsonObject(with: entityData) as? [String: Any],
              let entities = entityJSON["entities"] as? [String: Any],
              let entity = entities[entityId] as? [String: Any],
              let labels = entity["labels"] as? [String: Any] else {
            return nil
        }

        let enLabel = (labels["en"] as? [String: Any])?["value"] as? String ?? ""
        let ptLabel = (labels["pt"] as? [String: Any])?["value"] as? String ?? ""
        let firstLabel = (labels.values.first as? [String: Any])?["value"] as? String ?? ""
        let originalTitle = !enLabel.isEmpty ? enLabel : (!firstLabel.isEmpty ? firstLabel : ptLabel)
        guard !originalTitle.isEmpty else { return nil }
        return (originalTitle, ptLabel, "")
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

        let book = Book(id: isbn, title: title, authors: authors, isbn: isbn, coverURL: coverURL)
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
              let url = URL(string: "https://openlibrary.org/search.json?subject=\(encodedSubject)&limit=15") else {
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

                return Book(id: firstIsbn, title: title, authors: authors, isbn: isbns.first ?? "", coverURL: coverURL)
            }
        }
        return []
    }
}
