import Foundation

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
