import Foundation
import Combine
import SwiftUI
import Security
import NaturalLanguage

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

// MARK: - On-Device AI Configuration
enum RecommendationConfig {
    private static let maxResultsKey = "booknest_rec_max_results"
    private static let prioritizeAuthorsKey = "booknest_rec_prioritize_authors"

    static var maxResults: Int {
        get {
            let stored = UserDefaults.standard.integer(forKey: maxResultsKey)
            guard stored != 0 else { return 5 }
            return min(10, max(3, stored))
        }
        set {
            let clamped = min(10, max(3, newValue))
            UserDefaults.standard.set(clamped, forKey: maxResultsKey)
        }
    }

    static var prioritizeAuthors: Bool {
        get {
            if UserDefaults.standard.object(forKey: prioritizeAuthorsKey) == nil {
                return true
            }
            return UserDefaults.standard.bool(forKey: prioritizeAuthorsKey)
        }
        set {
            UserDefaults.standard.set(newValue, forKey: prioritizeAuthorsKey)
        }
    }
}

// MARK: - Google Gemini API Configuration
enum GeminiConfig {
    static let defaultModelName = "gemini-3.8-flash"
    private static let modelNameKey = "booknest_gemini_model_name"
    private static let apiKeyAccount = "gemini_api_key"

    static var apiKey: String {
        get {
            KeychainHelper.read(account: apiKeyAccount) ?? ""
        }
        set {
            let cleaned = newValue.trimmingCharacters(in: .whitespacesAndNewlines)
            if cleaned.isEmpty {
                KeychainHelper.delete(account: apiKeyAccount)
            } else {
                KeychainHelper.save(cleaned, account: apiKeyAccount)
            }
        }
    }

    static var hasAPIKey: Bool {
        !apiKey.isEmpty
    }

    static var modelName: String {
        get {
            let saved = UserDefaults.standard.string(forKey: modelNameKey)?
                .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            if saved.isEmpty || saved == "gemini-2.5-flash" {
                return defaultModelName
            }
            if saved == "gemini-2.5-flash-lite" {
                return "gemini-3.5-flash-lite"
            }
            return saved
        }
        set {
            let cleaned = newValue.trimmingCharacters(in: .whitespacesAndNewlines)
            UserDefaults.standard.set(cleaned.isEmpty ? defaultModelName : cleaned, forKey: modelNameKey)
        }
    }
}

// MARK: - User Taste Profile (Likes & Reviews)
struct UserTasteProfile {
    let likedBooks: [Book]
    let dislikedBooks: [Book]
    let favoriteAuthors: [String]
    let dislikedAuthors: Set<String>
    let ownedBookIDs: Set<String>
    let ownedNormalizedTitles: Set<String>

    static func normalizeTitle(_ title: String) -> String {
        let lowercased = title
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
        let filteredScalars = lowercased.unicodeScalars.map { scalar -> Character in
            CharacterSet.alphanumerics.contains(scalar) || CharacterSet.whitespaces.contains(scalar)
                ? Character(scalar)
                : " "
        }
        return String(filteredScalars)
            .split(whereSeparator: \.isWhitespace)
            .joined(separator: " ")
    }

    func matchesLikedBook(bookId: String, bookTitle: String?) -> Book? {
        if let direct = likedBooks.first(where: { $0.id == bookId }) {
            return direct
        }
        guard let bookTitle else { return nil }
        let normalized = Self.normalizeTitle(bookTitle)
        guard !normalized.isEmpty else { return nil }
        return likedBooks.first(where: { Self.normalizeTitle($0.title) == normalized })
    }

    static func build(from books: [Book], reviews: [Review]) -> UserTasteProfile {
        var effectiveRatings: [String: Int] = [:]

        for book in books {
            if let rating = book.userRating {
                effectiveRatings[book.id] = rating
            }
            let matchingReviews = reviews.filter { review in
                if review.bookId == book.id { return true }
                if let reviewTitle = review.bookTitle {
                    return normalizeTitle(reviewTitle) == normalizeTitle(book.title)
                }
                return false
            }
            if let maxReviewRating = matchingReviews.map(\.rating).max() {
                effectiveRatings[book.id] = max(effectiveRatings[book.id] ?? 0, maxReviewRating)
            }
        }

        var liked: [Book] = []
        var disliked: [Book] = []

        for book in books {
            let rating = effectiveRatings[book.id]
            if book.status == .dropped || (rating ?? 99) <= 2 {
                disliked.append(book)
            } else if (rating ?? 0) >= 4 || book.status == .read || book.status == .reading {
                liked.append(book)
            }
        }

        if liked.isEmpty {
            let dislikedIDs = Set(disliked.map(\.id))
            liked = books.filter { !dislikedIDs.contains($0.id) }
        }

        var authorScores: [String: Int] = [:]
        var authorDisplayNames: [String: String] = [:]

        for book in liked {
            let rating = effectiveRatings[book.id] ?? 0
            let weight = rating >= 5 ? 3 : (rating == 4 ? 2 : 1)
            for rawAuthor in book.authors {
                let author = rawAuthor.trimmingCharacters(in: .whitespacesAndNewlines)
                let key = author.lowercased()
                guard !author.isEmpty, key != "autor desconhecido" else { continue }
                authorDisplayNames[key] = authorDisplayNames[key] ?? author
                authorScores[key, default: 0] += weight
            }
        }

        let favoriteAuthors = authorScores
            .sorted { lhs, rhs in
                if lhs.value != rhs.value { return lhs.value > rhs.value }
                return lhs.key < rhs.key
            }
            .compactMap { authorDisplayNames[$0.key] }

        let favoriteAuthorKeys = Set(favoriteAuthors.map { $0.lowercased() })
        let dislikedAuthors = Set(
            disliked
                .flatMap(\.authors)
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
                .filter { !$0.isEmpty && $0 != "autor desconhecido" && !favoriteAuthorKeys.contains($0) }
        )

        return UserTasteProfile(
            likedBooks: liked,
            dislikedBooks: disliked,
            favoriteAuthors: favoriteAuthors,
            dislikedAuthors: dislikedAuthors,
            ownedBookIDs: Set(books.map(\.id)),
            ownedNormalizedTitles: Set(books.map { normalizeTitle($0.title) })
        )
    }
}

struct CollaborativeCandidate {
    let bookId: String
    let bookTitle: String?
    let score: Double
    let supportingUsersCount: Int
    let averageRating: Double
    let sharedLikedBookTitle: String
}

// MARK: - Collaborative Filtering + Genre Recommendation Engine
class OnDeviceRecommendationService {
    private let openLibrary = OpenLibraryService()

    static func findCollaborativeCandidates(
        profile: UserTasteProfile,
        allReviews: [Review],
        currentUsername: String?,
        excludingIDs: Set<String> = []
    ) -> [CollaborativeCandidate] {
        guard !profile.likedBooks.isEmpty else { return [] }

        let normalizedCurrentUser = currentUsername?
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased() ?? ""

        let positiveOtherReviews = allReviews.filter { review in
            let reviewer = review.username.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            return !reviewer.isEmpty && reviewer != normalizedCurrentUser && review.rating >= 4
        }

        let reviewsByUser = Dictionary(grouping: positiveOtherReviews) {
            $0.username.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        }

        struct AggregatedBook {
            let bookId: String
            var bookTitle: String?
            var score: Double
            var supportingUsers: Set<String>
            var ratingSum: Int
            var ratingCount: Int
            let sharedLikedBookTitle: String
        }

        var aggregated: [String: AggregatedBook] = [:]

        for (otherUser, userReviews) in reviewsByUser {
            var sharedTitles: [String] = []
            for review in userReviews {
                if let liked = profile.matchesLikedBook(bookId: review.bookId, bookTitle: review.bookTitle) {
                    sharedTitles.append(liked.title)
                }
            }

            guard let firstSharedTitle = sharedTitles.first else { continue }

            let denominator = max(1, profile.likedBooks.count + userReviews.count - sharedTitles.count)
            let similarity = (Double(sharedTitles.count) / Double(denominator)) * (1.0 + 0.25 * Double(sharedTitles.count))

            for review in userReviews {
                if profile.ownedBookIDs.contains(review.bookId) { continue }
                let normalizedTitle = review.bookTitle.map(UserTasteProfile.normalizeTitle) ?? ""
                if !normalizedTitle.isEmpty && profile.ownedNormalizedTitles.contains(normalizedTitle) { continue }

                let canonicalKey = !normalizedTitle.isEmpty ? "title:\(normalizedTitle)" : "id:\(review.bookId)"
                let contribution = similarity * (Double(review.rating) / 5.0)

                if var existing = aggregated[canonicalKey] {
                    existing.score += contribution
                    existing.supportingUsers.insert(otherUser)
                    existing.ratingSum += review.rating
                    existing.ratingCount += 1
                    if existing.bookTitle == nil { existing.bookTitle = review.bookTitle }
                    aggregated[canonicalKey] = existing
                } else {
                    aggregated[canonicalKey] = AggregatedBook(
                        bookId: review.bookId,
                        bookTitle: review.bookTitle,
                        score: contribution,
                        supportingUsers: [otherUser],
                        ratingSum: review.rating,
                        ratingCount: 1,
                        sharedLikedBookTitle: firstSharedTitle
                    )
                }
            }
        }

        return aggregated.values
            .map { item in
                let finalScore = excludingIDs.contains(item.bookId) ? item.score - 5.0 : item.score
                let avg = Double(item.ratingSum) / Double(max(1, item.ratingCount))
                return CollaborativeCandidate(
                    bookId: item.bookId,
                    bookTitle: item.bookTitle,
                    score: finalScore,
                    supportingUsersCount: item.supportingUsers.count,
                    averageRating: avg,
                    sharedLikedBookTitle: item.sharedLikedBookTitle
                )
            }
            .sorted { $0.score > $1.score }
    }

    static func rankCandidates(
        _ candidates: [Book],
        profile: UserTasteProfile,
        subjectByCandidateID: [String: String] = [:],
        prioritizeAuthors: Bool = true,
        limit: Int = 5,
        maxPerAuthor: Int = 1,
        excludingIDs: Set<String> = [],
        randomizeWithinTiers: Bool = false
    ) -> [RecommendedBook] {
        var seenTitles = profile.ownedNormalizedTitles
        var scored: [(book: Book, primaryAuthorKey: String, score: Double, reason: String)] = []

        let favoriteAuthorSet = Set(profile.favoriteAuthors.map { $0.lowercased() })

        for candidate in candidates {
            let normalizedTitle = UserTasteProfile.normalizeTitle(candidate.title)
            guard !profile.ownedBookIDs.contains(candidate.id),
                  !normalizedTitle.isEmpty,
                  !seenTitles.contains(normalizedTitle) else {
                continue
            }
            seenTitles.insert(normalizedTitle)

            var score = 0.0
            var matchedLikedTitle: String? = nil
            let matchedSubject = subjectByCandidateID[candidate.id]

            let candidateAuthorsLower = candidate.authors.map {
                $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            }
            let primaryAuthorKey = candidateAuthorsLower.first(where: { !$0.isEmpty && $0 != "autor desconhecido" }) ?? candidate.id

            if let matchedAuthor = candidateAuthorsLower.first(where: { favoriteAuthorSet.contains($0) }) {
                score += prioritizeAuthors ? 4.0 : 2.0
                matchedLikedTitle = profile.likedBooks.first(where: { book in
                    book.authors.contains { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == matchedAuthor }
                })?.title
            }

            if matchedSubject != nil {
                score += 3.0
            }

            if candidateAuthorsLower.contains(where: { profile.dislikedAuthors.contains($0) }) {
                score -= 3.0
            }

            if candidate.coverURL != nil {
                score += 0.5
            }

            if excludingIDs.contains(candidate.id) {
                score -= 5.0
            }

            if randomizeWithinTiers {
                score += Double.random(in: 0.0...0.5)
            }

            let reason: String
            if let matchedLikedTitle {
                reason = "Do mesmo autor de '\(matchedLikedTitle)', que está nos teus gostos."
            } else if let matchedSubject {
                reason = "Do género '\(matchedSubject)', semelhante aos livros que gostaste."
            } else if !profile.likedBooks.isEmpty {
                reason = "Sugestão baseada nos teus gostos literários."
            } else {
                reason = "Sugestão popular para começares a tua biblioteca."
            }

            scored.append((candidate, primaryAuthorKey, score, reason))
        }

        let sorted = scored.sorted { $0.score > $1.score }
        var authorCounts: [String: Int] = [:]
        var selected: [RecommendedBook] = []
        var skipped: [(book: Book, primaryAuthorKey: String, score: Double, reason: String)] = []

        for item in sorted {
            if selected.count >= limit { break }
            let count = authorCounts[item.primaryAuthorKey, default: 0]
            if count < maxPerAuthor {
                authorCounts[item.primaryAuthorKey] = count + 1
                selected.append(RecommendedBook(book: item.book, reason: item.reason))
            } else {
                skipped.append(item)
            }
        }

        if selected.count < limit {
            for item in skipped {
                if selected.count >= limit { break }
                selected.append(RecommendedBook(book: item.book, reason: item.reason))
            }
        }

        return selected
    }

    static func parseGeminiRecommendations(from rawText: String) throws -> [GeminiRecommendationItem] {
        let cleanJSON = rawText
            .replacingOccurrences(of: "```json", with: "")
            .replacingOccurrences(of: "```", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)

        let decoder = JSONDecoder()

        if let data = cleanJSON.data(using: .utf8) {
            if let direct = try? decoder.decode([GeminiRecommendationItem].self, from: data) {
                return direct
            }
            if let wrapped = try? decoder.decode([String: [GeminiRecommendationItem]].self, from: data),
               let firstArray = wrapped.values.first(where: { !$0.isEmpty }) ?? wrapped.values.first {
                return firstArray
            }
        }

        if let startIndex = cleanJSON.firstIndex(of: "["),
           let endIndex = cleanJSON.lastIndex(of: "]"),
           startIndex <= endIndex {
            let slice = String(cleanJSON[startIndex...endIndex])
            if let sliceData = slice.data(using: .utf8),
               let extracted = try? decoder.decode([GeminiRecommendationItem].self, from: sliceData) {
                return extracted
            }
        }

        throw RepositoryError.serverError(
            statusCode: 0,
            message: "Formato de resposta inválido do Gemini."
        )
    }

    private func buildGeminiPrompt(
        profile: UserTasteProfile,
        userReviews: [Review],
        collaborative: [CollaborativeCandidate],
        excludingTitles: [String],
        count: Int
    ) -> String {
        let likedLines = profile.likedBooks.prefix(10).map { book in
            let ratingText = book.userRating != nil ? " (\(book.userRating!)/5)" : ""
            return "- '\(book.title)' de \(book.authors.joined(separator: ", "))\(ratingText)"
        }.joined(separator: "\n")

        let reviewLines = userReviews.filter { $0.rating >= 4 }.prefix(5).map { review in
            let snippet = String(review.content.prefix(120))
            return "- \(review.bookTitle ?? review.bookId): \"\(snippet)\" (\(review.rating)/5)"
        }.joined(separator: "\n")

        let collabLines = collaborative.prefix(5).map { item in
            "- \(item.bookTitle ?? item.bookId) (apreciado por \(item.supportingUsersCount) leitor(es) que também gostaram de '\(item.sharedLikedBookTitle)')"
        }.joined(separator: "\n")

        let dislikedLines = profile.dislikedBooks.prefix(5).map { book in
            "- '\(book.title)' de \(book.authors.joined(separator: ", "))"
        }.joined(separator: "\n")

        let ownedAndExcluded = (profile.likedBooks.map(\.title) + profile.dislikedBooks.map(\.title) + excludingTitles)
            .prefix(20)
            .joined(separator: ", ")

        return """
        És um assistente especialista em recomendações literárias para a app BookNest.

        Livros de que o utilizador gostou:
        \(likedLines.isEmpty ? "Nenhum ainda." : likedLines)

        Comentários positivos do utilizador:
        \(reviewLines.isEmpty ? "Nenhum ainda." : reviewLines)

        Livros apreciados por leitores com gostos semelhantes:
        \(collabLines.isEmpty ? "Sem dados comunitários suficientes ainda." : collabLines)

        Livros a evitar (desistiu ou avaliou mal):
        \(dislikedLines.isEmpty ? "Nenhum." : dislikedLines)

        NÃO recomendes nenhum destes livros já vistos/na biblioteca:
        \(ownedAndExcluded.isEmpty ? "Nenhum." : ownedAndExcluded)

        Recomenda exatamente \(count) livros diferentes, de AUTORES DIFERENTES (máximo 1 livro por autor).
        Responde APENAS com um array JSON válido neste formato exato:
        [
          {"title": "Título do Livro", "author": "Autor", "reason": "Explicação curta de 1 frase em português"}
        ]
        """
    }

    private func callGemini(prompt: String, apiKey: String, model: String) async throws -> String {
        let encodedModel = model.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? GeminiConfig.defaultModelName
        guard let url = URL(string: "https://generativelanguage.googleapis.com/v1beta/models/\(encodedModel):generateContent") else {
            throw RepositoryError.invalidURL
        }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 30
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(apiKey, forHTTPHeaderField: "x-goog-api-key")

        let payload: [String: Any] = [
            "contents": [
                ["parts": [["text": prompt]]]
            ],
            "generationConfig": [
                "responseMimeType": "application/json",
                "temperature": 0.7
            ]
        ]
        request.httpBody = try JSONSerialization.data(withJSONObject: payload)

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let httpResponse = response as? HTTPURLResponse else {
            throw URLError(.badServerResponse)
        }

        guard (200..<300).contains(httpResponse.statusCode) else {
            var errorMessage: String? = nil
            if let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let errorObj = json["error"] as? [String: Any],
               let msg = errorObj["message"] as? String {
                errorMessage = msg
            }
            throw RepositoryError.serverError(
                statusCode: httpResponse.statusCode,
                message: errorMessage ?? "Erro da API Gemini (HTTP \(httpResponse.statusCode))."
            )
        }

        if let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
           let candidates = json["candidates"] as? [[String: Any]],
           let content = candidates.first?["content"] as? [String: Any],
           let parts = content["parts"] as? [[String: Any]],
           let text = parts.first?["text"] as? String {
            return text
        }

        throw RepositoryError.serverError(statusCode: 0, message: "Resposta vazia do Gemini.")
    }

    func testGeminiConnection(apiKey: String, model: String) async -> (Bool, String) {
        let trimmedKey = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedKey.isEmpty else {
            return (false, "Insere uma chave API do Gemini.")
        }
        let targetModel = model.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? GeminiConfig.defaultModelName
            : model.trimmingCharacters(in: .whitespacesAndNewlines)
        do {
            _ = try await callGemini(
                prompt: "Responde apenas com {\"status\":\"ok\"}",
                apiKey: trimmedKey,
                model: targetModel
            )
            return (true, "Ligado ao Gemini (\(targetModel)) com sucesso.")
        } catch {
            return (false, error.localizedDescription)
        }
    }

    func fetchAvailableGeminiModels(apiKey: String) async throws -> [String] {
        let trimmedKey = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedKey.isEmpty else {
            throw RepositoryError.serverError(statusCode: 0, message: "Insere uma chave API do Gemini primeiro.")
        }
        guard let url = URL(string: "https://generativelanguage.googleapis.com/v1beta/models") else {
            throw RepositoryError.invalidURL
        }

        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.timeoutInterval = 15
        request.setValue(trimmedKey, forHTTPHeaderField: "x-goog-api-key")

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let httpResponse = response as? HTTPURLResponse else {
            throw URLError(.badServerResponse)
        }

        guard (200..<300).contains(httpResponse.statusCode) else {
            var errorMessage: String? = nil
            if let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let errorObj = json["error"] as? [String: Any],
               let msg = errorObj["message"] as? String {
                errorMessage = msg
            }
            throw RepositoryError.serverError(
                statusCode: httpResponse.statusCode,
                message: errorMessage ?? "Erro ao listar modelos Gemini (HTTP \(httpResponse.statusCode))."
            )
        }

        guard let json = try JSONSerialization.jsonObject(with: data, options: []) as? [String: Any],
              let models = json["models"] as? [[String: Any]] else {
            return []
        }

        var seen = Set<String>()
        var result: [String] = []

        for model in models {
            guard let fullName = model["name"] as? String,
                  let methods = model["supportedGenerationMethods"] as? [String],
                  methods.contains("generateContent"),
                  fullName.lowercased().contains("gemini") else {
                continue
            }
            let shortName = fullName.replacingOccurrences(of: "models/", with: "")
            if !seen.contains(shortName) {
                seen.insert(shortName)
                result.append(shortName)
            }
        }

        return result.sorted { lhs, rhs in
            let lhsFlash = lhs.contains("flash")
            let rhsFlash = rhs.contains("flash")
            if lhsFlash != rhsFlash { return lhsFlash && !rhsFlash }
            return lhs > rhs
        }
    }

    func getRecommendations(
        for userBooks: [Book],
        userReviews: [Review],
        allReviews: [Review],
        currentUsername: String?,
        excludingIDs: Set<String> = [],
        excludingTitles: [String] = []
    ) async throws -> RecommendationResult {
        let profile = UserTasteProfile.build(from: userBooks, reviews: userReviews)
        let limit = RecommendationConfig.maxResults

        // Phase 1: User-based collaborative filtering ("users who liked the same books also liked...")
        let collaborativeCandidates = Self.findCollaborativeCandidates(
            profile: profile,
            allReviews: allReviews,
            currentUsername: currentUsername,
            excludingIDs: excludingIDs
        )

        var fallbackNotice: String? = nil

        if GeminiConfig.hasAPIKey {
            let model = GeminiConfig.modelName
            do {
                let prompt = buildGeminiPrompt(
                    profile: profile,
                    userReviews: userReviews,
                    collaborative: collaborativeCandidates,
                    excludingTitles: excludingTitles,
                    count: limit
                )
                let rawText = try await callGemini(prompt: prompt, apiKey: GeminiConfig.apiKey, model: model)
                let items = try Self.parseGeminiRecommendations(from: rawText)

                var geminiBooks: [RecommendedBook] = []
                var seenTitles = profile.ownedNormalizedTitles
                var authorCounts: [String: Int] = [:]

                for item in items {
                    if geminiBooks.count >= limit { break }
                    let normalizedItemTitle = UserTasteProfile.normalizeTitle(item.title)
                    guard !normalizedItemTitle.isEmpty, !seenTitles.contains(normalizedItemTitle) else {
                        continue
                    }

                    let query = "\(item.title) \(item.author)"
                    let resolved = (try? await openLibrary.searchBooks(query: query).first) ?? Book(
                        id: UUID().uuidString,
                        title: item.title,
                        authors: [item.author],
                        isbn: "",
                        coverURL: nil
                    )

                    let resolvedTitle = UserTasteProfile.normalizeTitle(resolved.title)
                    guard !profile.ownedBookIDs.contains(resolved.id),
                          !seenTitles.contains(resolvedTitle) else {
                        continue
                    }

                    let authorKey = (resolved.authors.first ?? item.author)
                        .trimmingCharacters(in: .whitespacesAndNewlines)
                        .lowercased()
                    if !authorKey.isEmpty && authorKey != "autor desconhecido" && authorCounts[authorKey, default: 0] >= 1 {
                        continue
                    }

                    seenTitles.insert(normalizedItemTitle)
                    seenTitles.insert(resolvedTitle)
                    if !authorKey.isEmpty && authorKey != "autor desconhecido" {
                        authorCounts[authorKey, default: 0] += 1
                    }
                    geminiBooks.append(RecommendedBook(book: resolved, reason: item.reason))
                }

                if !geminiBooks.isEmpty {
                    return RecommendationResult(
                        books: geminiBooks,
                        engineLabel: "Gemini (\(model))",
                        fallbackNotice: nil
                    )
                }
            } catch {
                fallbackNotice = "Gemini indisponível (\(error.localizedDescription)). A mostrar sugestões locais."
            }
        }

        var results: [RecommendedBook] = []
        var usedTitles = profile.ownedNormalizedTitles
        var usedIDs = Set<String>()
        var authorCounts: [String: Int] = [:]

        for candidate in collaborativeCandidates {
            if results.count >= limit { break }

            var resolvedBook: Book? = nil
            let cleanId = OpenLibraryService.normalizeISBN(candidate.bookId)
            if cleanId.count == 10 || cleanId.count == 13 {
                resolvedBook = try? await openLibrary.fetchBookBy(isbn: cleanId)
            }
            if resolvedBook == nil, let title = candidate.bookTitle, !title.isEmpty {
                resolvedBook = try? await openLibrary.searchBooks(query: title).first
            }

            let book = resolvedBook ?? Book(
                id: candidate.bookId,
                title: candidate.bookTitle ?? "Livro Recomendado",
                authors: ["Autor Desconhecido"],
                isbn: cleanId,
                coverURL: nil
            )

            let normalizedTitle = UserTasteProfile.normalizeTitle(book.title)
            guard !usedIDs.contains(book.id),
                  !normalizedTitle.isEmpty,
                  !usedTitles.contains(normalizedTitle) else {
                continue
            }

            let authorKey = book.authors.first?
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .lowercased() ?? book.id
            if authorKey != "autor desconhecido" && authorCounts[authorKey, default: 0] >= 1 {
                continue
            }

            usedIDs.insert(book.id)
            usedTitles.insert(normalizedTitle)
            if authorKey != "autor desconhecido" {
                authorCounts[authorKey, default: 0] += 1
            }

            let avgText = String(format: "%.1f", candidate.averageRating)
            let reason: String
            if candidate.supportingUsersCount > 1 {
                reason = "\(candidate.supportingUsersCount) leitores que também gostaram de '\(candidate.sharedLikedBookTitle)' avaliaram este livro com \(avgText)★."
            } else {
                reason = "Leitores que também gostaram de '\(candidate.sharedLikedBookTitle)' recomendaram este livro (\(avgText)★)."
            }

            results.append(RecommendedBook(book: book, reason: reason))
        }

        let remainingSlots = limit - results.count
        if remainingSlots <= 0 {
            return RecommendationResult(
                books: results,
                engineLabel: "Filtragem Colaborativa + Géneros",
                fallbackNotice: fallbackNotice
            )
        }

        // Phase 2: Real Open Library genres/subjects + favorite authors fallback
        var subjectCandidates: [Book] = []
        var subjectByCandidateID: [String: String] = [:]
        var lastError: Error? = nil
        var anySuccess = false

        var fetchedSubjects: [String] = []
        var seenSubjects = Set<String>()
        for likedBook in profile.likedBooks.shuffled().prefix(3) {
            let bookSubjects = await openLibrary.fetchSubjects(for: likedBook)
            for subject in bookSubjects {
                let key = subject.lowercased()
                if !seenSubjects.contains(key) {
                    seenSubjects.insert(key)
                    fetchedSubjects.append(subject)
                }
            }
        }

        for subject in fetchedSubjects.shuffled().prefix(3) {
            do {
                let books = try await openLibrary.searchBooksBySubject(subject)
                anySuccess = true
                for book in books {
                    subjectByCandidateID[book.id] = subjectByCandidateID[book.id] ?? subject
                }
                subjectCandidates.append(contentsOf: books)
            } catch {
                lastError = error
            }
        }

        let authorQueries = profile.favoriteAuthors.count > 2
            ? Array(profile.favoriteAuthors.shuffled().prefix(2))
            : Array(profile.favoriteAuthors.prefix(2))

        for author in authorQueries {
            do {
                let books = try await openLibrary.searchBooks(query: author)
                anySuccess = true
                subjectCandidates.append(contentsOf: books)
            } catch {
                lastError = error
            }
        }

        if fetchedSubjects.isEmpty && authorQueries.isEmpty {
            let discoverySubjects = ["fiction", "mystery", "science fiction", "history", "fantasy"]
            if let subject = discoverySubjects.randomElement() {
                do {
                    let books = try await openLibrary.searchBooksBySubject(subject)
                    anySuccess = true
                    for book in books {
                        subjectByCandidateID[book.id] = subject
                    }
                    subjectCandidates.append(contentsOf: books)
                } catch {
                    lastError = error
                }
            }
        }

        if results.isEmpty && !anySuccess, let lastError {
            throw lastError
        }

        let fallbackRanked = Self.rankCandidates(
            subjectCandidates.filter { !usedIDs.contains($0.id) },
            profile: profile,
            subjectByCandidateID: subjectByCandidateID,
            prioritizeAuthors: RecommendationConfig.prioritizeAuthors,
            limit: remainingSlots,
            maxPerAuthor: 1,
            excludingIDs: excludingIDs.union(usedIDs),
            randomizeWithinTiers: true
        )

        results.append(contentsOf: fallbackRanked)
        return RecommendationResult(
            books: results,
            engineLabel: "Filtragem Colaborativa + Géneros",
            fallbackNotice: fallbackNotice
        )
    }
}

// MARK: - Server Configuration
enum ServerConfig {
    static let defaultBaseURL = "http://192.168.221.1:3000/api"
    private static let baseURLKey = "booknest_server_base_url"
    
    static var baseURL: String {
        get {
            let saved = UserDefaults.standard.string(forKey: baseURLKey)?
                .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            return saved.isEmpty ? defaultBaseURL : saved.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        }
        set {
            let cleaned = newValue
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            UserDefaults.standard.set(cleaned, forKey: baseURLKey)
        }
    }
}

// MARK: - Auth Session Storage (Keychain for token + UserDefaults for profile)
private enum KeychainHelper {
    private static let service = "org.projeto.booknest"

    static func save(_ value: String, account: String = "auth_token") {
        guard let data = value.data(using: .utf8) else { return }
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        SecItemDelete(query as CFDictionary)
        var attributes = query
        attributes[kSecValueData as String] = data
        attributes[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        SecItemAdd(attributes as CFDictionary, nil)
    }

    static func read(account: String = "auth_token") -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        guard status == errSecSuccess,
              let data = result as? Data,
              let string = String(data: data, encoding: .utf8) else {
            return nil
        }
        return string
    }

    static func delete(account: String = "auth_token") {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        SecItemDelete(query as CFDictionary)
    }
}

enum AuthSession {
    private static let tokenKey = "booknest_auth_token"
    private static let userKey = "booknest_auth_user"
    
    static var token: String? {
        get {
            if let keychainToken = KeychainHelper.read() {
                return keychainToken
            }
            if let legacyToken = UserDefaults.standard.string(forKey: tokenKey) {
                KeychainHelper.save(legacyToken)
                UserDefaults.standard.removeObject(forKey: tokenKey)
                return legacyToken
            }
            return nil
        }
        set {
            UserDefaults.standard.removeObject(forKey: tokenKey)
            if let newValue, !newValue.isEmpty {
                KeychainHelper.save(newValue)
            } else {
                KeychainHelper.delete()
            }
        }
    }
    
    static var user: User? {
        get {
            guard let data = UserDefaults.standard.data(forKey: userKey) else { return nil }
            return try? JSONDecoder().decode(User.self, from: data)
        }
        set {
            if let newValue, let data = try? JSONEncoder().encode(newValue) {
                UserDefaults.standard.set(data, forKey: userKey)
            } else {
                UserDefaults.standard.removeObject(forKey: userKey)
            }
        }
    }
    
    static func clear() {
        token = nil
        user = nil
    }
}

enum RepositoryError: LocalizedError {
    case invalidURL
    case unauthorized
    case serverError(statusCode: Int, message: String? = nil)
    
    var errorDescription: String? {
        switch self {
        case .invalidURL:
            return "URL do servidor inválido."
        case .unauthorized:
            return "Sessão inválida ou expirada. Inicia sessão novamente."
        case .serverError(let statusCode, let message):
            if let message, !message.isEmpty {
                return message
            }
            return "O servidor respondeu com erro (HTTP \(statusCode))."
        }
    }
}

private func parseServerErrorMessage(from data: Data) -> String? {
    guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
          let message = json["error"] as? String else {
        return nil
    }
    return message
}

// MARK: - Auth Service
class AuthService {
    private var baseURLString: String {
        ServerConfig.baseURL
    }
    
    private func makeURL(pathComponents: [String]) throws -> URL {
        guard var url = URL(string: baseURLString) else {
            throw RepositoryError.invalidURL
        }
        for component in pathComponents {
            url.appendPathComponent(component)
        }
        return url
    }
    
    private func sendJSONRequest<Body: Encodable>(pathComponents: [String], body: Body) async throws -> (Data, HTTPURLResponse) {
        let url = try makeURL(pathComponents: pathComponents)
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 15
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(body)
        
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let httpResponse = response as? HTTPURLResponse else {
            throw URLError(.badServerResponse)
        }
        return (data, httpResponse)
    }
    
    func register(name: String, email: String, password: String) async throws -> AuthResponse {
        let payload = ["name": name, "email": email, "password": password]
        let (data, response) = try await sendJSONRequest(pathComponents: ["auth", "register"], body: payload)
        guard (200..<300).contains(response.statusCode) else {
            throw RepositoryError.serverError(statusCode: response.statusCode, message: parseServerErrorMessage(from: data))
        }
        return try JSONDecoder().decode(AuthResponse.self, from: data)
    }
    
    func login(email: String, password: String) async throws -> AuthResponse {
        let payload = ["email": email, "password": password]
        let (data, response) = try await sendJSONRequest(pathComponents: ["auth", "login"], body: payload)
        guard (200..<300).contains(response.statusCode) else {
            if response.statusCode == 401 {
                throw RepositoryError.serverError(statusCode: 401, message: parseServerErrorMessage(from: data) ?? "Email ou palavra-passe inválidos.")
            }
            throw RepositoryError.serverError(statusCode: response.statusCode, message: parseServerErrorMessage(from: data))
        }
        return try JSONDecoder().decode(AuthResponse.self, from: data)
    }
    
    func fetchCurrentUser(token: String) async throws -> User {
        let url = try makeURL(pathComponents: ["auth", "me"])
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.timeoutInterval = 15
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let httpResponse = response as? HTTPURLResponse else {
            throw URLError(.badServerResponse)
        }
        if httpResponse.statusCode == 401 {
            throw RepositoryError.unauthorized
        }
        guard (200..<300).contains(httpResponse.statusCode) else {
            throw RepositoryError.serverError(statusCode: httpResponse.statusCode, message: parseServerErrorMessage(from: data))
        }
        return try JSONDecoder().decode(User.self, from: data)
    }
    
    func logout(token: String) async {
        guard let url = try? makeURL(pathComponents: ["auth", "logout"]) else { return }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 10
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        _ = try? await URLSession.shared.data(for: request)
    }
}

// MARK: - Repository Pattern (Local Persistence + Web Server)
protocol BookRepository {
    func fetchBooks() async throws -> [Book]
    func fetchBook(bookId: String) async throws -> Book?
    func saveBook(_ book: Book) async throws
    func updateBookStatus(bookId: String, status: ReadingStatus) async throws
    func deleteBook(bookId: String) async throws
    
    func fetchReviews() async throws -> [Review]
    func fetchReviews(bookId: String, bookTitle: String?) async throws -> [Review]
    func fetchUserReviews() async throws -> [Review]
    func saveReview(_ review: Review) async throws
}

extension BookRepository {
    func fetchReviews(bookId: String) async throws -> [Review] {
        try await fetchReviews(bookId: bookId, bookTitle: nil)
    }
}

class LocalBookRepository: BookRepository {
    private let booksKey = "booknest_saved_books_v1"
    private let reviewsKey = "booknest_saved_reviews_v1"
    
    func fetchBooks() async throws -> [Book] {
        guard let data = UserDefaults.standard.data(forKey: booksKey) else { return [] }
        return (try? JSONDecoder().decode([Book].self, from: data)) ?? []
    }
    
    func fetchBook(bookId: String) async throws -> Book? {
        let books = try await fetchBooks()
        return books.first(where: { $0.id == bookId })
    }
    
    func saveBook(_ book: Book) async throws {
        var current = try await fetchBooks()
        if !current.contains(where: { $0.id == book.id }) {
            current.append(book)
            if let data = try? JSONEncoder().encode(current) {
                UserDefaults.standard.set(data, forKey: booksKey)
            }
        }
    }
    
    func updateBookStatus(bookId: String, status: ReadingStatus) async throws {
        var current = try await fetchBooks()
        if let index = current.firstIndex(where: { $0.id == bookId }) {
            current[index].status = status
            if let data = try? JSONEncoder().encode(current) {
                UserDefaults.standard.set(data, forKey: booksKey)
            }
        }
    }
    
    func deleteBook(bookId: String) async throws {
        var current = try await fetchBooks()
        current.removeAll { $0.id == bookId }
        if let data = try? JSONEncoder().encode(current) {
            UserDefaults.standard.set(data, forKey: booksKey)
        }
    }
    
    func fetchReviews() async throws -> [Review] {
        guard let data = UserDefaults.standard.data(forKey: reviewsKey) else { return [] }
        return (try? JSONDecoder().decode([Review].self, from: data)) ?? []
    }
    
    func fetchReviews(bookId: String, bookTitle: String?) async throws -> [Review] {
        let reviews = try await fetchReviews()
        let normalizedTitle = bookTitle?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return reviews.filter { review in
            if review.bookId == bookId { return true }
            if let normalizedTitle, !normalizedTitle.isEmpty,
               let reviewTitle = review.bookTitle?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
               reviewTitle == normalizedTitle {
                return true
            }
            return false
        }
    }
    
    func fetchUserReviews() async throws -> [Review] {
        let reviews = try await fetchReviews()
        if let currentName = AuthSession.user?.name {
            return reviews.filter { $0.username.caseInsensitiveCompare(currentName) == .orderedSame }
        }
        return reviews
    }
    
    func saveReview(_ review: Review) async throws {
        var current = try await fetchReviews()
        current.insert(review, at: 0)
        if let data = try? JSONEncoder().encode(current) {
            UserDefaults.standard.set(data, forKey: reviewsKey)
        }
    }
}

class RemoteBookRepository: BookRepository {
    private var baseURLString: String {
        ServerConfig.baseURL
    }
    
    private func makeEncoder() -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        return encoder
    }
    
    private func makeDecoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            let container = try decoder.singleValueContainer()
            let dateString = try container.decode(String.self)
            
            let fractionalFormatter = ISO8601DateFormatter()
            fractionalFormatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            if let date = fractionalFormatter.date(from: dateString) {
                return date
            }
            
            let standardFormatter = ISO8601DateFormatter()
            standardFormatter.formatOptions = [.withInternetDateTime]
            if let date = standardFormatter.date(from: dateString) {
                return date
            }
            
            throw DecodingError.dataCorruptedError(
                in: container,
                debugDescription: "Invalid ISO8601 date string: \(dateString)"
            )
        }
        return decoder
    }
    
    private func makeURL(pathComponents: [String] = [], queryItems: [URLQueryItem] = []) throws -> URL {
        guard var url = URL(string: baseURLString) else {
            throw RepositoryError.invalidURL
        }
        for component in pathComponents {
            url.appendPathComponent(component)
        }
        if !queryItems.isEmpty {
            guard var components = URLComponents(url: url, resolvingAgainstBaseURL: false) else {
                throw RepositoryError.invalidURL
            }
            components.queryItems = queryItems
            guard let finalURL = components.url else {
                throw RepositoryError.invalidURL
            }
            return finalURL
        }
        return url
    }
    
    private func makeRequest(url: URL, method: String, body: Data? = nil) -> URLRequest {
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.timeoutInterval = 15
        request.cachePolicy = .reloadIgnoringLocalCacheData
        if let token = AuthSession.token {
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }
        if let body {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = body
        }
        return request
    }
    
    private func validateResponse(_ response: URLResponse, data: Data) throws {
        guard let httpResponse = response as? HTTPURLResponse else {
            throw URLError(.badServerResponse)
        }
        if httpResponse.statusCode == 401 {
            throw RepositoryError.unauthorized
        }
        guard (200..<300).contains(httpResponse.statusCode) else {
            throw RepositoryError.serverError(
                statusCode: httpResponse.statusCode,
                message: parseServerErrorMessage(from: data)
            )
        }
    }
    
    func checkHealth() async -> Bool {
        guard let url = try? makeURL(pathComponents: ["health"]) else { return false }
        let request = makeRequest(url: url, method: "GET")
        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            try validateResponse(response, data: data)
            return true
        } catch {
            return false
        }
    }
    
    func fetchBooks() async throws -> [Book] {
        let url = try makeURL(pathComponents: ["books"])
        let (data, response) = try await URLSession.shared.data(for: makeRequest(url: url, method: "GET"))
        try validateResponse(response, data: data)
        return try makeDecoder().decode([Book].self, from: data)
    }
    
    func fetchBook(bookId: String) async throws -> Book? {
        let url = try makeURL(pathComponents: ["books", bookId])
        let (data, response) = try await URLSession.shared.data(for: makeRequest(url: url, method: "GET"))
        if let httpResponse = response as? HTTPURLResponse, httpResponse.statusCode == 404 {
            return nil
        }
        try validateResponse(response, data: data)
        return try makeDecoder().decode(Book.self, from: data)
    }
    
    func saveBook(_ book: Book) async throws {
        let url = try makeURL(pathComponents: ["books"])
        let body = try makeEncoder().encode(book)
        let (data, response) = try await URLSession.shared.data(for: makeRequest(url: url, method: "POST", body: body))
        try validateResponse(response, data: data)
    }
    
    func updateBookStatus(bookId: String, status: ReadingStatus) async throws {
        let url = try makeURL(pathComponents: ["books", bookId])
        let body = try makeEncoder().encode(["status": status.rawValue])
        let (data, response) = try await URLSession.shared.data(for: makeRequest(url: url, method: "PATCH", body: body))
        try validateResponse(response, data: data)
    }
    
    func deleteBook(bookId: String) async throws {
        let url = try makeURL(pathComponents: ["books", bookId])
        let (data, response) = try await URLSession.shared.data(for: makeRequest(url: url, method: "DELETE"))
        try validateResponse(response, data: data)
    }
    
    func fetchReviews() async throws -> [Review] {
        let url = try makeURL(pathComponents: ["reviews"])
        let (data, response) = try await URLSession.shared.data(for: makeRequest(url: url, method: "GET"))
        try validateResponse(response, data: data)
        return try makeDecoder().decode([Review].self, from: data)
    }
    
    func fetchReviews(bookId: String, bookTitle: String?) async throws -> [Review] {
        var queryItems = [URLQueryItem(name: "bookId", value: bookId)]
        if let bookTitle, !bookTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            queryItems.append(URLQueryItem(name: "title", value: bookTitle))
        }
        let url = try makeURL(
            pathComponents: ["reviews"],
            queryItems: queryItems
        )
        let (data, response) = try await URLSession.shared.data(for: makeRequest(url: url, method: "GET"))
        try validateResponse(response, data: data)
        return try makeDecoder().decode([Review].self, from: data)
    }
    
    func fetchUserReviews() async throws -> [Review] {
        let url = try makeURL(
            pathComponents: ["reviews"],
            queryItems: [URLQueryItem(name: "mine", value: "true")]
        )
        let (data, response) = try await URLSession.shared.data(for: makeRequest(url: url, method: "GET"))
        try validateResponse(response, data: data)
        return try makeDecoder().decode([Review].self, from: data)
    }
    
    func saveReview(_ review: Review) async throws {
        let url = try makeURL(pathComponents: ["reviews"])
        let body = try makeEncoder().encode(review)
        let (data, response) = try await URLSession.shared.data(for: makeRequest(url: url, method: "POST", body: body))
        try validateResponse(response, data: data)
    }
}

// MARK: - User Library Manager
@MainActor
class LibraryManager: ObservableObject {
    @Published var currentUser: User? = nil
    @Published var books: [Book] = []
    @Published var reviews: [Review] = []
    @Published var userReviews: [Review] = []
    @Published var isLoadingData: Bool = false
    @Published var errorMessage: String? = nil
    
    var isAuthenticated: Bool {
        currentUser != nil && AuthSession.token != nil
    }
    
    var firstName: String {
        let name = currentUser?.name.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return name.split(separator: " ").first.map(String.init) ?? "Leitor"
    }
    
    @Published var searchPath = NavigationPath()
    @Published var recommendationsPath = NavigationPath()
    @Published var libraryPath = NavigationPath()
    @Published var profilePath = NavigationPath()
    
    @Published var selectedTab: Int = 0 {
        didSet {
            if oldValue != selectedTab {
                resetAllNavigation()
            }
        }
    }
    
    private let repository: BookRepository
    private let authService: AuthService
    private var pendingBookMutations = 0
    
    init(repository: BookRepository = RemoteBookRepository(), authService: AuthService = AuthService()) {
        self.repository = repository
        self.authService = authService
        
        if let savedUser = AuthSession.user, AuthSession.token != nil {
            self.currentUser = savedUser
            Task { await restoreSession() }
        }
    }
    
    func restoreSession() async {
        guard let token = AuthSession.token else { return }
        do {
            let freshUser = try await authService.fetchCurrentUser(token: token)
            self.currentUser = freshUser
            AuthSession.user = freshUser
            await loadInitialData()
        } catch RepositoryError.unauthorized {
            clearLocalSession()
        } catch {
            // Keep cached user if server is temporarily unreachable and surface error
            await loadInitialData()
        }
    }
    
    func register(name: String, email: String, password: String) async throws {
        let response = try await authService.register(name: name, email: email, password: password)
        AuthSession.token = response.token
        AuthSession.user = response.user
        self.currentUser = response.user
        self.selectedTab = 0
        await loadInitialData()
    }
    
    func login(email: String, password: String) async throws {
        let response = try await authService.login(email: email, password: password)
        AuthSession.token = response.token
        AuthSession.user = response.user
        self.currentUser = response.user
        self.selectedTab = 0
        await loadInitialData()
    }
    
    func logout() async {
        if let token = AuthSession.token {
            await authService.logout(token: token)
        }
        clearLocalSession()
    }
    
    private func clearLocalSession() {
        AuthSession.clear()
        self.currentUser = nil
        self.books = []
        self.reviews = []
        self.userReviews = []
        self.errorMessage = nil
        self.selectedTab = 0
        resetAllNavigation()
    }
    
    func loadInitialData() async {
        guard isAuthenticated else { return }
        isLoadingData = true
        errorMessage = nil
        do {
            async let fetchedBooks = repository.fetchBooks()
            async let fetchedReviews = repository.fetchReviews()
            async let fetchedUserReviews = repository.fetchUserReviews()
            self.books = try await fetchedBooks
            self.reviews = try await fetchedReviews
            self.userReviews = try await fetchedUserReviews
        } catch RepositoryError.unauthorized {
            clearLocalSession()
        } catch {
            self.errorMessage = "Erro ao ligar ao servidor: \(error.localizedDescription)"
            print("Erro ao carregar dados: \(error.localizedDescription)")
        }
        isLoadingData = false
    }
    
    func refreshBooks() async {
        guard isAuthenticated else { return }
        if pendingBookMutations > 0 { return }
        isLoadingData = true
        do {
            let fetchedBooks = try await repository.fetchBooks()
            if pendingBookMutations == 0 {
                self.books = fetchedBooks
            }
            errorMessage = nil
        } catch RepositoryError.unauthorized {
            clearLocalSession()
        } catch {
            self.errorMessage = "Erro ao carregar biblioteca: \(error.localizedDescription)"
        }
        isLoadingData = false
    }
    
    func refreshBookDetails(book: Book) async {
        guard isAuthenticated else { return }
        do {
            async let fetchedBook = repository.fetchBook(bookId: book.id)
            async let fetchedReviews = repository.fetchReviews(bookId: book.id, bookTitle: book.title)
            
            if let updatedBook = try await fetchedBook {
                if let index = books.firstIndex(where: { $0.id == book.id }) {
                    books[index] = updatedBook
                } else {
                    books.append(updatedBook)
                }
            }
            
            let bookReviews = try await fetchedReviews
            mergeBookReviews(bookReviews, for: book)
            errorMessage = nil
        } catch RepositoryError.unauthorized {
            clearLocalSession()
        } catch {
            self.errorMessage = "Erro ao carregar detalhes do livro: \(error.localizedDescription)"
        }
    }
    
    func fetchReviewsForBook(_ book: Book) async -> [Review] {
        guard isAuthenticated else { return reviewsFor(book: book) }
        do {
            let bookReviews = try await repository.fetchReviews(bookId: book.id, bookTitle: book.title)
            mergeBookReviews(bookReviews, for: book)
            errorMessage = nil
            return bookReviews
        } catch RepositoryError.unauthorized {
            clearLocalSession()
            return []
        } catch {
            self.errorMessage = "Erro ao carregar críticas: \(error.localizedDescription)"
            return reviewsFor(book: book)
        }
    }
    
    private func mergeBookReviews(_ fetched: [Review], for book: Book) {
        let fetchedIds = Set(fetched.map(\.id))
        reviews.removeAll { review in
            fetchedIds.contains(review.id) || matchesBook(review, book: book)
        }
        reviews.insert(contentsOf: fetched, at: 0)
    }
    
    private func matchesBook(_ review: Review, book: Book) -> Bool {
        if review.bookId == book.id { return true }
        let targetTitle = book.title.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let reviewTitle = review.bookTitle?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() ?? ""
        return !targetTitle.isEmpty && !reviewTitle.isEmpty && reviewTitle == targetTitle
    }
    
    func refreshUserReviews() async {
        guard isAuthenticated else { return }
        isLoadingData = true
        do {
            self.userReviews = try await repository.fetchUserReviews()
            errorMessage = nil
        } catch RepositoryError.unauthorized {
            clearLocalSession()
        } catch {
            self.errorMessage = "Erro ao carregar as tuas avaliações: \(error.localizedDescription)"
        }
        isLoadingData = false
    }
    
    func resetAllNavigation() {
        searchPath = NavigationPath()
        recommendationsPath = NavigationPath()
        libraryPath = NavigationPath()
        profilePath = NavigationPath()
    }
    
    func addBook(_ book: Book) {
        guard !books.contains(where: { $0.id == book.id }) else { return }
        books.append(book)
        pendingBookMutations += 1
        Task {
            do {
                try await repository.saveBook(book)
                errorMessage = nil
            } catch RepositoryError.unauthorized {
                clearLocalSession()
            } catch {
                books.removeAll { $0.id == book.id }
                errorMessage = "Erro ao guardar livro no servidor: \(error.localizedDescription)"
            }
            pendingBookMutations = max(0, pendingBookMutations - 1)
        }
    }
    
    func updateStatus(for bookId: String, status: ReadingStatus) {
        if let index = books.firstIndex(where: { $0.id == bookId }) {
            let previousStatus = books[index].status
            books[index].status = status
            pendingBookMutations += 1
            Task {
                do {
                    try await repository.updateBookStatus(bookId: bookId, status: status)
                    errorMessage = nil
                } catch RepositoryError.unauthorized {
                    clearLocalSession()
                } catch {
                    if let currentIndex = books.firstIndex(where: { $0.id == bookId }) {
                        books[currentIndex].status = previousStatus
                    }
                    errorMessage = "Erro ao atualizar estado no servidor: \(error.localizedDescription)"
                }
                pendingBookMutations = max(0, pendingBookMutations - 1)
            }
        }
    }
    
    func removeBook(bookId: String) {
        guard let originalIndex = books.firstIndex(where: { $0.id == bookId }) else { return }
        let removedBook = books.remove(at: originalIndex)
        pendingBookMutations += 1
        Task {
            do {
                try await repository.deleteBook(bookId: bookId)
                errorMessage = nil
            } catch RepositoryError.unauthorized {
                clearLocalSession()
            } catch {
                if !books.contains(where: { $0.id == removedBook.id }) {
                    books.insert(removedBook, at: min(originalIndex, books.count))
                }
                errorMessage = "Erro ao remover livro do servidor: \(error.localizedDescription)"
            }
            pendingBookMutations = max(0, pendingBookMutations - 1)
        }
    }
    
    @discardableResult
    func addReview(bookId: String, bookTitle: String? = nil, content: String, rating: Int) async -> Bool {
        let authorName = currentUser?.name ?? "Utilizador"
        let newReview = Review(
            bookId: bookId,
            bookTitle: bookTitle,
            username: authorName,
            content: content,
            rating: rating
        )
        reviews.insert(newReview, at: 0)
        userReviews.insert(newReview, at: 0)
        
        let bookIndex = books.firstIndex(where: { $0.id == bookId })
        let previousRating = bookIndex.map { books[$0].userRating } ?? nil
        if let bookIndex {
            books[bookIndex].userRating = rating
        }
        
        do {
            try await repository.saveReview(newReview)
            errorMessage = nil
            return true
        } catch RepositoryError.unauthorized {
            clearLocalSession()
            return false
        } catch {
            reviews.removeAll { $0.id == newReview.id }
            userReviews.removeAll { $0.id == newReview.id }
            if let currentBookIndex = books.firstIndex(where: { $0.id == bookId }) {
                books[currentBookIndex].userRating = previousRating
            }
            errorMessage = "Erro ao guardar crítica no servidor: \(error.localizedDescription)"
            return false
        }
    }
    
    func reviewsFor(bookId: String) -> [Review] {
        reviews.filter { $0.bookId == bookId }
    }
    
    func reviewsFor(book: Book) -> [Review] {
        reviews.filter { matchesBook($0, book: book) }
    }
}
