//
//  projetoTests.swift
//  projetoTests
//
//  Created by Hugo on 26/11/2026.
//

import XCTest
@testable import projeto

final class projetoTests: XCTestCase {

    override func setUpWithError() throws {
        UserDefaults.standard.removeObject(forKey: "booknest_saved_books_v1")
        UserDefaults.standard.removeObject(forKey: "booknest_saved_reviews_v1")
    }

    override func tearDownWithError() throws {
        UserDefaults.standard.removeObject(forKey: "booknest_saved_books_v1")
        UserDefaults.standard.removeObject(forKey: "booknest_saved_reviews_v1")
    }

    func testBookAndReviewCodableRoundTrip() throws {
        let book = Book(
            id: "9780132350884",
            title: "Clean Code",
            authors: ["Robert C. Martin"],
            isbn: "9780132350884",
            coverURL: URL(string: "https://covers.openlibrary.org/b/id/123-M.jpg"),
            status: .reading,
            userRating: 5
        )
        let encodedBook = try JSONEncoder().encode(book)
        let decodedBook = try JSONDecoder().decode(Book.self, from: encodedBook)
        XCTAssertEqual(decodedBook, book)

        let review = Review(
            bookId: book.id,
            bookTitle: book.title,
            username: "Hugo",
            content: "Excelente livro sobre boas práticas.",
            rating: 5
        )
        let encodedReview = try JSONEncoder().encode(review)
        let decodedReview = try JSONDecoder().decode(Review.self, from: encodedReview)
        XCTAssertEqual(decodedReview.id, review.id)
        XCTAssertEqual(decodedReview.bookId, review.bookId)
        XCTAssertEqual(decodedReview.rating, review.rating)
        XCTAssertEqual(decodedReview.content, review.content)
    }

    func testLocalBookRepositoryCRUD() async throws {
        let repo = LocalBookRepository()
        let book = Book(
            id: "9780201616224",
            title: "The Pragmatic Programmer",
            authors: ["Andrew Hunt", "David Thomas"],
            isbn: "9780201616224",
            coverURL: nil
        )

        try await repo.saveBook(book)
        var fetched = try await repo.fetchBooks()
        XCTAssertEqual(fetched.count, 1)
        XCTAssertEqual(fetched.first?.status, .interested)

        try await repo.updateBookStatus(bookId: book.id, status: .read)
        let updated = try await repo.fetchBook(bookId: book.id)
        XCTAssertEqual(updated?.status, .read)

        let review = Review(
            bookId: book.id,
            bookTitle: book.title,
            username: "Hugo",
            content: "Leitura obrigatória.",
            rating: 5
        )
        try await repo.saveReview(review)
        let bookReviews = try await repo.fetchReviews(bookId: book.id, bookTitle: book.title)
        XCTAssertEqual(bookReviews.count, 1)

        try await repo.deleteBook(bookId: book.id)
        fetched = try await repo.fetchBooks()
        XCTAssertTrue(fetched.isEmpty)
    }

    func testGemmaRecommendationJSONParsing() throws {
        let plainArray = """
        [
          {"title": "Dune", "author": "Frank Herbert", "reason": "Clássico de ficção científica."}
        ]
        """
        let parsedPlain = try GemmaRecommendationService.parseRecommendations(from: plainArray)
        XCTAssertEqual(parsedPlain.count, 1)
        XCTAssertEqual(parsedPlain.first?.title, "Dune")

        let fencedArray = """
        ```json
        [
          {"title": "1984", "author": "George Orwell", "reason": "Distopia marcante."}
        ]
        ```
        """
        let parsedFenced = try GemmaRecommendationService.parseRecommendations(from: fencedArray)
        XCTAssertEqual(parsedFenced.count, 1)
        XCTAssertEqual(parsedFenced.first?.author, "George Orwell")

        let wrappedObject = """
        {
          "recommendations": [
            {"title": "Foundation", "author": "Isaac Asimov", "reason": "Ficção épica."}
          ]
        }
        """
        let parsedWrapped = try GemmaRecommendationService.parseRecommendations(from: wrappedObject)
        XCTAssertEqual(parsedWrapped.count, 1)
        XCTAssertEqual(parsedWrapped.first?.title, "Foundation")
    }

    func testNormalizeISBN() {
        XCTAssertEqual(OpenLibraryService.normalizeISBN(" 978-0-13-235088-4 "), "9780132350884")
        XCTAssertEqual(OpenLibraryService.normalizeISBN("0-201-61622-X"), "020161622X")
    }
}
