import Foundation
import Security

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

// MARK: - Auth Session Storage (Keychain for token/keys + UserDefaults for profile)
enum KeychainHelper {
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

func parseServerErrorMessage(from data: Data) -> String? {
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
    func updateBookProgress(bookId: String, currentPage: Int?, totalPages: Int?) async throws
    func deleteBook(bookId: String) async throws

    func fetchReviews() async throws -> [Review]
    func fetchReviews(bookId: String, bookTitle: String?) async throws -> [Review]
    func fetchUserReviews() async throws -> [Review]
    func saveReview(_ review: Review) async throws
    func updateReview(reviewId: UUID, content: String, rating: Int) async throws -> Review
    func deleteReview(reviewId: UUID) async throws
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

    func updateBookProgress(bookId: String, currentPage: Int?, totalPages: Int?) async throws {
        var current = try await fetchBooks()
        if let index = current.firstIndex(where: { $0.id == bookId }) {
            current[index].currentPage = currentPage
            current[index].totalPages = totalPages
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

    func updateReview(reviewId: UUID, content: String, rating: Int) async throws -> Review {
        var current = try await fetchReviews()
        guard let index = current.firstIndex(where: { $0.id == reviewId }) else {
            throw RepositoryError.serverError(statusCode: 404, message: "Avaliação não encontrada.")
        }
        let existing = current[index]
        let updated = Review(
            id: existing.id,
            bookId: existing.bookId,
            bookTitle: existing.bookTitle,
            username: existing.username,
            content: content,
            rating: rating,
            date: existing.date,
            isMine: existing.isMine ?? true
        )
        current[index] = updated
        if let data = try? JSONEncoder().encode(current) {
            UserDefaults.standard.set(data, forKey: reviewsKey)
        }
        return updated
    }

    func deleteReview(reviewId: UUID) async throws {
        var current = try await fetchReviews()
        current.removeAll { $0.id == reviewId }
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

    func updateBookProgress(bookId: String, currentPage: Int?, totalPages: Int?) async throws {
        let url = try makeURL(pathComponents: ["books", bookId])
        let payload: [String: Any] = [
            "currentPage": currentPage as Any? ?? NSNull(),
            "totalPages": totalPages as Any? ?? NSNull()
        ]
        let body = try JSONSerialization.data(withJSONObject: payload, options: [])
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

    func updateReview(reviewId: UUID, content: String, rating: Int) async throws -> Review {
        let url = try makeURL(pathComponents: ["reviews", reviewId.uuidString])
        struct UpdateReviewPayload: Encodable {
            let content: String
            let rating: Int
        }
        let body = try makeEncoder().encode(UpdateReviewPayload(content: content, rating: rating))
        let (data, response) = try await URLSession.shared.data(for: makeRequest(url: url, method: "PATCH", body: body))
        try validateResponse(response, data: data)
        return try makeDecoder().decode(Review.self, from: data)
    }

    func deleteReview(reviewId: UUID) async throws {
        let url = try makeURL(pathComponents: ["reviews", reviewId.uuidString])
        let (data, response) = try await URLSession.shared.data(for: makeRequest(url: url, method: "DELETE"))
        try validateResponse(response, data: data)
    }
}
