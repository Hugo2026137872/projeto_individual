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

        if let olBook = await fetchBookFromOpenLibrary(isbn: cleanISBN) {
            return olBook
        }

        return await fetchBookFromAppleBooks(isbn: cleanISBN)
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

        let olResults = try await searchOpenLibrary(query: trimmed)
        if !olResults.isEmpty {
            return olResults
        }

        if Self.isISBNQuery(trimmed) {
            if let appleBook = await fetchBookFromAppleBooks(isbn: Self.normalizeISBN(trimmed)) {
                return [appleBook]
            }
            return []
        }

        return await searchBooksFromAppleBooks(query: trimmed)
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

        let olResults = try await searchOpenLibrary(query: trimmed)
        if !olResults.isEmpty {
            return BookSearchResult(books: olResults, infoNotice: nil)
        }

        if Self.isISBNQuery(trimmed) {
            let cleanISBN = Self.normalizeISBN(trimmed)
            if let appleBook = await fetchBookFromAppleBooks(isbn: cleanISBN) {
                return BookSearchResult(
                    books: [appleBook],
                    infoNotice: "Livro encontrado na Apple Books (edição não disponível na Open Library)."
                )
            }
            return BookSearchResult(
                books: [],
                infoNotice: "Este ISBN (\(cleanISBN)) não foi encontrado na Open Library nem na Apple Books. Pesquisa pelo título ou autor do livro."
            )
        }

        let appleBooks = await searchBooksFromAppleBooks(query: trimmed)
        if !appleBooks.isEmpty {
            return BookSearchResult(
                books: appleBooks,
                infoNotice: "Resultados obtidos via Apple Books (sem resultados na Open Library)."
            )
        }

        return BookSearchResult(books: [], infoNotice: nil)
    }

    // MARK: - Apple Books Fallback API

    private func fetchBookFromAppleBooks(isbn cleanISBN: String) async -> Book? {
        guard let encoded = cleanISBN.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) else {
            return nil
        }

        let urls = [
            "https://itunes.apple.com/lookup?isbn=\(encoded)&country=pt",
            "https://itunes.apple.com/lookup?isbn=\(encoded)"
        ]

        for urlString in urls {
            guard let url = URL(string: urlString),
                  let (data, response) = try? await URLSession.shared.data(from: url),
                  let httpResponse = response as? HTTPURLResponse,
                  (200..<300).contains(httpResponse.statusCode),
                  let book = Self.parseAppleBooksJSON(from: data, fallbackISBN: cleanISBN).first else {
                continue
            }
            return book
        }

        return nil
    }

    private func searchBooksFromAppleBooks(query: String) async -> [Book] {
        let cleanedQuery = query
            .split(whereSeparator: \.isWhitespace)
            .filter { !$0.lowercased().hasPrefix("subject:") }
            .joined(separator: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)

        guard !cleanedQuery.isEmpty,
              let encoded = cleanedQuery.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) else {
            return []
        }

        let urls = [
            "https://itunes.apple.com/search?term=\(encoded)&media=ebook&country=pt&limit=15",
            "https://itunes.apple.com/search?term=\(encoded)&media=ebook&limit=15"
        ]

        for urlString in urls {
            guard let url = URL(string: urlString),
                  let (data, response) = try? await URLSession.shared.data(from: url),
                  let httpResponse = response as? HTTPURLResponse,
                  (200..<300).contains(httpResponse.statusCode) else {
                continue
            }
            let books = Self.parseAppleBooksJSON(from: data, fallbackISBN: nil)
            if !books.isEmpty {
                return books
            }
        }

        return []
    }

    static func parseAppleBooksJSON(from data: Data, fallbackISBN: String? = nil) -> [Book] {
        guard let json = try? JSONSerialization.jsonObject(with: data, options: []) as? [String: Any],
              let results = json["results"] as? [[String: Any]] else {
            return []
        }

        return results.compactMap { item in
            guard let rawTitle = item["trackName"] as? String else { return nil }
            let title = rawTitle.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !title.isEmpty else { return nil }

            let rawAuthor = (item["artistName"] as? String)?
                .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let authors = rawAuthor.isEmpty ? ["Autor Desconhecido"] : [rawAuthor]

            let isbn = fallbackISBN ?? ""
            let id: String
            if let fallbackISBN, !fallbackISBN.isEmpty {
                id = fallbackISBN
            } else if let trackId = item["trackId"] as? Int {
                id = "apple-\(trackId)"
            } else {
                id = UUID().uuidString
            }

            var coverURL: URL? = nil
            if let artwork100 = item["artworkUrl100"] as? String, !artwork100.isEmpty {
                let highRes = artwork100.replacingOccurrences(of: "100x100bb", with: "600x600bb")
                coverURL = URL(string: highRes)
            } else if let artwork60 = item["artworkUrl60"] as? String, !artwork60.isEmpty {
                coverURL = URL(string: artwork60)
            }

            return Book(id: id, title: title, authors: authors, isbn: isbn, coverURL: coverURL)
        }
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
