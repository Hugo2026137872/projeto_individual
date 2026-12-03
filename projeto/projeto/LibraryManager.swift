import Foundation
import Combine
import SwiftUI

struct LibraryImportSummary {
    let importedCount: Int
    let skippedCount: Int
    let failedCount: Int
}

enum LibraryCacheStore {
    static let booksKey = "booknest_saved_books_v1"
    static let reviewsKey = "booknest_saved_reviews_v1"
    static let userReviewsKey = "booknest_saved_user_reviews_v1"

    static func saveBooks(_ books: [Book], defaults: UserDefaults = .standard) {
        if let data = try? JSONEncoder().encode(books) {
            defaults.set(data, forKey: booksKey)
        }
    }

    static func loadBooks(defaults: UserDefaults = .standard) -> [Book] {
        guard let data = defaults.data(forKey: booksKey),
              let decoded = try? JSONDecoder().decode([Book].self, from: data) else {
            return []
        }
        return decoded
    }

    static func saveReviews(_ reviews: [Review], defaults: UserDefaults = .standard) {
        if let data = try? JSONEncoder().encode(reviews) {
            defaults.set(data, forKey: reviewsKey)
        }
    }

    static func loadReviews(defaults: UserDefaults = .standard) -> [Review] {
        guard let data = defaults.data(forKey: reviewsKey),
              let decoded = try? JSONDecoder().decode([Review].self, from: data) else {
            return []
        }
        return decoded
    }

    static func saveUserReviews(_ reviews: [Review], defaults: UserDefaults = .standard) {
        if let data = try? JSONEncoder().encode(reviews) {
            defaults.set(data, forKey: userReviewsKey)
        }
    }

    static func loadUserReviews(defaults: UserDefaults = .standard) -> [Review] {
        guard let data = defaults.data(forKey: userReviewsKey),
              let decoded = try? JSONDecoder().decode([Review].self, from: data) else {
            return []
        }
        return decoded
    }

    static func clear(defaults: UserDefaults = .standard) {
        defaults.removeObject(forKey: booksKey)
        defaults.removeObject(forKey: reviewsKey)
        defaults.removeObject(forKey: userReviewsKey)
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
    @Published var scannerPath = NavigationPath()
    @Published var recommendationsPath = NavigationPath()
    @Published var libraryPath = NavigationPath()
    @Published var profilePath = NavigationPath()
    @Published var pendingSearchQuery: String? = nil

    @Published var selectedTab: Int = 1 {
        didSet {
            if oldValue != selectedTab {
                resetAllNavigation()
            }
        }
    }

    private let repository: BookRepository
    private let authService: AuthService
    private var pendingBookMutations = 0
    private var lastBooksSyncAt: Date? = nil
    private var lastUserReviewsSyncAt: Date? = nil
    private let cacheTTL: TimeInterval = 300

    init(repository: BookRepository = RemoteBookRepository(), authService: AuthService = AuthService()) {
        self.repository = repository
        self.authService = authService

        if let savedUser = AuthSession.user, AuthSession.token != nil {
            self.currentUser = savedUser
            self.books = LibraryCacheStore.loadBooks()
            self.reviews = LibraryCacheStore.loadReviews()
            self.userReviews = LibraryCacheStore.loadUserReviews()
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
        self.selectedTab = 1
        await loadInitialData()
    }

    func login(email: String, password: String) async throws {
        let response = try await authService.login(email: email, password: password)
        AuthSession.token = response.token
        AuthSession.user = response.user
        self.currentUser = response.user
        self.selectedTab = 1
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
        self.selectedTab = 1
        lastBooksSyncAt = nil
        lastUserReviewsSyncAt = nil
        LibraryCacheStore.clear()
        BookCoverImageCache.shared.clear()
        resetAllNavigation()
    }

    func clearLocalCache() {
        LibraryCacheStore.clear()
        BookCoverImageCache.shared.clear()
        URLCache.shared.removeAllCachedResponses()
        lastBooksSyncAt = nil
        lastUserReviewsSyncAt = nil
    }

    private func persistCache() {
        LibraryCacheStore.saveBooks(books)
        LibraryCacheStore.saveReviews(reviews)
        LibraryCacheStore.saveUserReviews(userReviews)
    }

    func loadInitialData() async {
        guard isAuthenticated else { return }
        isLoadingData = true
        errorMessage = nil
        do {
            async let fetchedBooks = repository.fetchBooks()
            async let fetchedReviews = repository.fetchReviews()
            async let fetchedUserReviews = repository.fetchUserReviews()
            let resolvedBooks = try await fetchedBooks
            if pendingBookMutations == 0 {
                self.books = resolvedBooks
                lastBooksSyncAt = Date()
            }
            self.reviews = try await fetchedReviews
            self.userReviews = try await fetchedUserReviews
            lastUserReviewsSyncAt = Date()
            persistCache()
        } catch RepositoryError.unauthorized {
            clearLocalSession()
        } catch {
            self.errorMessage = "Erro ao ligar ao servidor: \(error.localizedDescription)"
            print("Erro ao carregar dados: \(error.localizedDescription)")
        }
        isLoadingData = false
    }

    func refreshBooks(force: Bool = false) async {
        guard isAuthenticated else { return }
        if pendingBookMutations > 0 { return }
        if !force, let lastSync = lastBooksSyncAt, Date().timeIntervalSince(lastSync) < cacheTTL {
            return
        }
        isLoadingData = true
        do {
            let fetchedBooks = try await repository.fetchBooks()
            if pendingBookMutations == 0 {
                self.books = fetchedBooks
                lastBooksSyncAt = Date()
                LibraryCacheStore.saveBooks(self.books)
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
            LibraryCacheStore.saveBooks(books)
            LibraryCacheStore.saveReviews(reviews)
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
            LibraryCacheStore.saveReviews(reviews)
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

    func refreshUserReviews(force: Bool = false) async {
        guard isAuthenticated else { return }
        if !force, let lastSync = lastUserReviewsSyncAt, Date().timeIntervalSince(lastSync) < cacheTTL {
            return
        }
        isLoadingData = true
        do {
            self.userReviews = try await repository.fetchUserReviews()
            lastUserReviewsSyncAt = Date()
            LibraryCacheStore.saveUserReviews(self.userReviews)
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
        scannerPath = NavigationPath()
        recommendationsPath = NavigationPath()
        libraryPath = NavigationPath()
        profilePath = NavigationPath()
    }

    func openSearchForISBN(_ isbn: String, resolvedBook: Book? = nil) {
        selectedTab = 1
        if let resolvedBook {
            pendingSearchQuery = nil
            searchPath.append(resolvedBook)
        } else {
            pendingSearchQuery = isbn
        }
    }

    func containsBook(_ book: Book) -> Bool {
        let cleanISBN = OpenLibraryService.normalizeISBN(book.isbn)
        return books.contains { existing in
            if existing.id == book.id { return true }
            let existingISBN = OpenLibraryService.normalizeISBN(existing.isbn)
            return !cleanISBN.isEmpty && !existingISBN.isEmpty && existingISBN == cleanISBN
        }
    }

    @discardableResult
    func addBook(_ book: Book) async -> Bool {
        guard !containsBook(book) else { return true }

        var bookToSave = book
        if bookToSave.totalPages == nil {
            bookToSave.totalPages = await OpenLibraryService().fetchTotalPages(for: bookToSave)
        }

        guard !containsBook(bookToSave) else { return true }

        books.append(bookToSave)
        pendingBookMutations += 1

        do {
            try await repository.saveBook(bookToSave)
            LibraryCacheStore.saveBooks(books)
            errorMessage = nil
            pendingBookMutations = max(0, pendingBookMutations - 1)
            return true
        } catch RepositoryError.unauthorized {
            pendingBookMutations = max(0, pendingBookMutations - 1)
            clearLocalSession()
            return false
        } catch {
            books.removeAll { $0.id == bookToSave.id }
            errorMessage = "Erro ao guardar livro no servidor: \(error.localizedDescription)"
            pendingBookMutations = max(0, pendingBookMutations - 1)
            return false
        }
    }

    func ensureTotalPages(for bookId: String) async {
        guard let book = books.first(where: { $0.id == bookId }), book.totalPages == nil else {
            return
        }
        guard let pages = await OpenLibraryService().fetchTotalPages(for: book), pages > 0 else {
            return
        }
        guard let latestBook = books.first(where: { $0.id == bookId }), latestBook.totalPages == nil else {
            return
        }
        updateReadingProgress(for: bookId, currentPage: latestBook.currentPage, totalPages: pages)
    }

    func importBooks(_ importedBooks: [Book]) async -> LibraryImportSummary {
        var existingIDs = Set(books.map(\.id))
        var existingISBNs = Set(
            books.map { OpenLibraryService.normalizeISBN($0.isbn) }
                .filter { !$0.isEmpty }
        )

        var importedCount = 0
        var skippedCount = 0
        var failedCount = 0

        for book in importedBooks {
            let cleanISBN = OpenLibraryService.normalizeISBN(book.isbn)
            if existingIDs.contains(book.id) || (!cleanISBN.isEmpty && existingISBNs.contains(cleanISBN)) {
                skippedCount += 1
                continue
            }

            let ok = await addBook(book)
            if ok {
                importedCount += 1
                existingIDs.insert(book.id)
                if !cleanISBN.isEmpty {
                    existingISBNs.insert(cleanISBN)
                }
            } else {
                failedCount += 1
            }
        }

        return LibraryImportSummary(
            importedCount: importedCount,
            skippedCount: skippedCount,
            failedCount: failedCount
        )
    }

    func updateStatus(for bookId: String, status: ReadingStatus) {
        if let index = books.firstIndex(where: { $0.id == bookId }) {
            let previousStatus = books[index].status
            books[index].status = status
            let needsTotalPages = (status == .reading && books[index].totalPages == nil)
            pendingBookMutations += 1
            Task {
                do {
                    try await repository.updateBookStatus(bookId: bookId, status: status)
                    LibraryCacheStore.saveBooks(books)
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
                if needsTotalPages {
                    await ensureTotalPages(for: bookId)
                }
            }
        }
    }

    func updateReadingProgress(for bookId: String, currentPage: Int?, totalPages: Int?) {
        guard let index = books.firstIndex(where: { $0.id == bookId }) else { return }

        let normalizedTotal = totalPages.flatMap { $0 > 0 ? $0 : nil }
        let normalizedCurrent: Int?
        if let rawCurrent = currentPage, rawCurrent >= 0 {
            if let total = normalizedTotal {
                normalizedCurrent = min(rawCurrent, total)
            } else {
                normalizedCurrent = rawCurrent
            }
        } else {
            normalizedCurrent = nil
        }

        let previousCurrent = books[index].currentPage
        let previousTotal = books[index].totalPages
        books[index].currentPage = normalizedCurrent
        books[index].totalPages = normalizedTotal
        LibraryCacheStore.saveBooks(books)

        pendingBookMutations += 1
        Task {
            do {
                try await repository.updateBookProgress(
                    bookId: bookId,
                    currentPage: normalizedCurrent,
                    totalPages: normalizedTotal
                )
                LibraryCacheStore.saveBooks(books)
                errorMessage = nil
            } catch RepositoryError.unauthorized {
                clearLocalSession()
            } catch {
                if let currentIndex = books.firstIndex(where: { $0.id == bookId }) {
                    books[currentIndex].currentPage = previousCurrent
                    books[currentIndex].totalPages = previousTotal
                    LibraryCacheStore.saveBooks(books)
                }
                errorMessage = "Erro ao atualizar progresso no servidor: \(error.localizedDescription)"
            }
            pendingBookMutations = max(0, pendingBookMutations - 1)
        }
    }

    func removeBook(bookId: String) {
        guard let originalIndex = books.firstIndex(where: { $0.id == bookId }) else { return }
        let removedBook = books.remove(at: originalIndex)
        pendingBookMutations += 1
        Task {
            do {
                try await repository.deleteBook(bookId: bookId)
                LibraryCacheStore.saveBooks(books)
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
            rating: rating,
            isMine: true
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
            persistCache()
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

    @discardableResult
    func updateReview(_ review: Review, content: String, rating: Int) async -> Bool {
        let reviewsIndex = reviews.firstIndex(where: { $0.id == review.id })
        let userReviewsIndex = userReviews.firstIndex(where: { $0.id == review.id })
        let bookIndex = books.firstIndex(where: { $0.id == review.bookId })
        let previousBookRating = bookIndex.map { books[$0].userRating } ?? nil

        let optimistic = Review(
            id: review.id,
            bookId: review.bookId,
            bookTitle: review.bookTitle,
            username: review.username,
            content: content,
            rating: rating,
            date: review.date,
            isMine: review.isMine ?? true
        )

        if let reviewsIndex { reviews[reviewsIndex] = optimistic }
        if let userReviewsIndex { userReviews[userReviewsIndex] = optimistic }
        if let bookIndex { books[bookIndex].userRating = rating }

        do {
            let saved = try await repository.updateReview(reviewId: review.id, content: content, rating: rating)
            if let idx = reviews.firstIndex(where: { $0.id == review.id }) {
                reviews[idx] = saved
            }
            if let idx = userReviews.firstIndex(where: { $0.id == review.id }) {
                userReviews[idx] = saved
            }
            persistCache()
            errorMessage = nil
            return true
        } catch RepositoryError.unauthorized {
            clearLocalSession()
            return false
        } catch {
            if let reviewsIndex { reviews[reviewsIndex] = review }
            if let userReviewsIndex { userReviews[userReviewsIndex] = review }
            if let currentBookIndex = books.firstIndex(where: { $0.id == review.bookId }) {
                books[currentBookIndex].userRating = previousBookRating
            }
            errorMessage = "Erro ao atualizar crítica no servidor: \(error.localizedDescription)"
            return false
        }
    }

    @discardableResult
    func deleteReview(_ review: Review) async -> Bool {
        let reviewsIndex = reviews.firstIndex(where: { $0.id == review.id })
        let userReviewsIndex = userReviews.firstIndex(where: { $0.id == review.id })
        let bookIndex = books.firstIndex(where: { $0.id == review.bookId })
        let previousBookRating = bookIndex.map { books[$0].userRating } ?? nil

        reviews.removeAll { $0.id == review.id }
        userReviews.removeAll { $0.id == review.id }
        if let bookIndex {
            let remainingRating = userReviews.first(where: { $0.bookId == review.bookId })?.rating
            books[bookIndex].userRating = remainingRating
        }

        do {
            try await repository.deleteReview(reviewId: review.id)
            persistCache()
            errorMessage = nil
            return true
        } catch RepositoryError.unauthorized {
            clearLocalSession()
            return false
        } catch {
            if let reviewsIndex {
                reviews.insert(review, at: min(reviewsIndex, reviews.count))
            }
            if let userReviewsIndex {
                userReviews.insert(review, at: min(userReviewsIndex, userReviews.count))
            }
            if let currentBookIndex = books.firstIndex(where: { $0.id == review.bookId }) {
                books[currentBookIndex].userRating = previousBookRating
            }
            errorMessage = "Erro ao apagar crítica no servidor: \(error.localizedDescription)"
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
