import Foundation

// MARK: - Open Library API Service
class OpenLibraryService {
    static func normalizeISBN(_ raw: String) -> String {
        raw.replacingOccurrences(of: "-", with: "")
            .replacingOccurrences(of: " ", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    func fetchBookBy(isbn: String) async throws -> Book? {
        let cleanISBN = Self.normalizeISBN(isbn)
        guard !cleanISBN.isEmpty else { return nil }

        let urlString = "https://openlibrary.org/api/books?bibkeys=ISBN:\(cleanISBN)&format=json&jscmd=data"
        guard let url = URL(string: urlString) else { return nil }

        let (data, response) = try await URLSession.shared.data(from: url)
        if let httpResponse = response as? HTTPURLResponse,
           !(200..<300).contains(httpResponse.statusCode) {
            throw URLError(.badServerResponse)
        }

        if let json = try JSONSerialization.jsonObject(with: data, options: []) as? [String: Any],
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
        return nil
    }

    func searchBooks(query: String) async throws -> [Book] {
        guard !query.trimmingCharacters(in: .whitespaces).isEmpty,
              let encodedQuery = query.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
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
