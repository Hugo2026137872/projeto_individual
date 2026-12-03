import Foundation

struct User: Identifiable, Codable, Equatable {
    let id: String
    let name: String
    let email: String
}

struct AuthResponse: Codable {
    let token: String
    let user: User
}

enum ReadingStatus: String, CaseIterable, Codable {
    case interested = "Com interesse"
    case reading = "A ler"
    case read = "Lido"
    case dropped = "Desisti de ler"
}

struct Book: Identifiable, Codable, Hashable {
    let id: String
    let title: String
    let authors: [String]
    let isbn: String
    let coverURL: URL?
    var status: ReadingStatus = .interested
    var userRating: Int? = nil
    var source: String? = nil
    var currentPage: Int? = nil
    var totalPages: Int? = nil

    var readingProgressPercentage: Int? {
        guard let total = totalPages, total > 0,
              let current = currentPage, current >= 0 else {
            return nil
        }
        let ratio = Double(current) / Double(total) * 100.0
        return min(100, max(0, Int(ratio.rounded())))
    }

    var statusBadgeText: String {
        if status == .reading, let pct = readingProgressPercentage {
            return "A ler · \(pct)%"
        }
        return status.rawValue
    }

    var displaySource: String {
        if let source {
            let trimmed = source.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty {
                return trimmed
            }
        }
        if let host = coverURL?.host?.lowercased() {
            if host.contains("bnportugal") {
                return "Biblioteca Nacional de Portugal"
            }
            if host.contains("porbase") {
                return "PORBASE"
            }
            if host.contains("openlibrary") {
                return "Open Library"
            }
        }
        return "catálogo externo"
    }
}

struct Review: Identifiable, Codable, Hashable {
    var id: UUID
    let bookId: String
    let bookTitle: String?
    let username: String
    let content: String
    let rating: Int
    var date: Date
    let isMine: Bool?
    
    init(
        id: UUID = UUID(),
        bookId: String,
        bookTitle: String? = nil,
        username: String,
        content: String,
        rating: Int,
        date: Date = Date(),
        isMine: Bool? = nil
    ) {
        self.id = id
        self.bookId = bookId
        self.bookTitle = bookTitle
        self.username = username
        self.content = content
        self.rating = rating
        self.date = date
        self.isMine = isMine
    }
}

struct GeminiRecommendationItem: Codable {
    let title: String
    let author: String
    let reason: String
}

struct RecommendedBook: Identifiable {
    let id = UUID()
    let book: Book
    let reason: String
}

struct RecommendationResult {
    let books: [RecommendedBook]
    let engineLabel: String
    let fallbackNotice: String?
}
