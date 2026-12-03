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
        var bookReviews = try await repo.fetchReviews(bookId: book.id, bookTitle: book.title)
        XCTAssertEqual(bookReviews.count, 1)

        let updatedReview = try await repo.updateReview(reviewId: review.id, content: "Editado.", rating: 4)
        XCTAssertEqual(updatedReview.content, "Editado.")
        XCTAssertEqual(updatedReview.rating, 4)
        bookReviews = try await repo.fetchReviews(bookId: book.id, bookTitle: book.title)
        XCTAssertEqual(bookReviews.first?.content, "Editado.")

        try await repo.deleteReview(reviewId: review.id)
        bookReviews = try await repo.fetchReviews(bookId: book.id, bookTitle: book.title)
        XCTAssertTrue(bookReviews.isEmpty)

        try await repo.deleteBook(bookId: book.id)
        fetched = try await repo.fetchBooks()
        XCTAssertTrue(fetched.isEmpty)
    }

    func testReviewDecodingWithIsMine() throws {
        let json = """
        {
          "id": "11111111-1111-1111-1111-111111111111",
          "bookId": "9780132350884",
          "bookTitle": "Clean Code",
          "username": "Maria",
          "content": "Ótimo!",
          "rating": 5,
          "date": "2026-12-01T10:00:00.000Z",
          "isMine": true
        }
        """.data(using: .utf8)!
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let decoded = try decoder.decode(Review.self, from: json)
        XCTAssertEqual(decoded.isMine, true)
        XCTAssertEqual(decoded.username, "Maria")
    }

    func testUserTasteProfileLikesAndDislikes() {
        let likedBook = Book(
            id: "1",
            title: "Clean Architecture",
            authors: ["Robert C. Martin"],
            isbn: "111",
            coverURL: nil,
            status: .read,
            userRating: 5
        )
        let droppedBook = Book(
            id: "2",
            title: "Boring Manual",
            authors: ["Bad Author"],
            isbn: "222",
            coverURL: nil,
            status: .dropped,
            userRating: 1
        )
        let review = Review(
            bookId: "1",
            bookTitle: "Clean Architecture",
            username: "Hugo",
            content: "Excelente arquitetura de software e design.",
            rating: 5
        )

        let profile = UserTasteProfile.build(from: [likedBook, droppedBook], reviews: [review])

        XCTAssertEqual(profile.likedBooks.map(\.id), ["1"])
        XCTAssertEqual(profile.dislikedBooks.map(\.id), ["2"])
        XCTAssertEqual(profile.favoriteAuthors, ["Robert C. Martin"])
        XCTAssertTrue(profile.dislikedAuthors.contains("bad author"))
        XCTAssertTrue(profile.ownedBookIDs.contains("1"))
        XCTAssertTrue(profile.ownedBookIDs.contains("2"))
    }

    func testOnDeviceRecommendationRanking() {
        let ownedBook = Book(
            id: "owned-1",
            title: "Clean Code",
            authors: ["Robert C. Martin"],
            isbn: "9780132350884",
            coverURL: nil,
            status: .read,
            userRating: 5
        )
        let profile = UserTasteProfile.build(from: [ownedBook], reviews: [])

        let candidates = [
            ownedBook,
            Book(
                id: "cand-1",
                title: "Clean Coder",
                authors: ["Robert C. Martin"],
                isbn: "9780137081073",
                coverURL: URL(string: "https://covers.openlibrary.org/b/id/1-M.jpg")
            ),
            Book(
                id: "cand-1-dup",
                title: "Clean Coder!",
                authors: ["Robert C. Martin"],
                isbn: "9780137081073",
                coverURL: nil
            ),
            Book(
                id: "cand-2",
                title: "Gardening Basics",
                authors: ["Jane Doe"],
                isbn: "9999999999",
                coverURL: nil
            )
        ]

        let ranked = OnDeviceRecommendationService.rankCandidates(candidates, profile: profile, limit: 5)

        XCTAssertEqual(ranked.count, 2)
        XCTAssertEqual(ranked.first?.book.id, "cand-1")
        XCTAssertFalse(ranked.contains(where: { $0.book.id == "owned-1" }))
        XCTAssertFalse(ranked.contains(where: { $0.book.id == "cand-1-dup" }))
        XCTAssertFalse(ranked.first?.reason.isEmpty ?? true)
    }

    func testNormalizeISBN() {
        XCTAssertEqual(OpenLibraryService.normalizeISBN(" 978-0-13-235088-4 "), "9780132350884")
        XCTAssertEqual(OpenLibraryService.normalizeISBN("0-201-61622-X"), "020161622X")
        XCTAssertTrue(OpenLibraryService.isISBNQuery("978-989-582-140-2"))
        XCTAssertTrue(OpenLibraryService.isISBNQuery("020161622X"))
        XCTAssertFalse(OpenLibraryService.isISBNQuery("Clean Code"))
    }

    func testOpenLibraryEditionParsing() {
        let json = """
        {
          "title": "Livro Exemplo",
          "by_statement": "Autor Teste",
          "authors": [{"key": "/authors/OL123A"}],
          "covers": [123456]
        }
        """.data(using: .utf8)!

        let parsed = OpenLibraryService.parseEditionJSON(from: json, isbn: "9789895821402")
        XCTAssertNotNil(parsed)
        XCTAssertEqual(parsed?.book.id, "9789895821402")
        XCTAssertEqual(parsed?.book.title, "Livro Exemplo")
        XCTAssertEqual(parsed?.authors, ["Autor Teste"])
        XCTAssertEqual(parsed?.authorKeys, ["/authors/OL123A"])
        XCTAssertEqual(parsed?.book.coverURL?.absoluteString, "https://covers.openlibrary.org/b/id/123456-M.jpg")
    }

    func testGoogleBooksJSONParsing() {
        let jsonWithISBN = """
        {
          "totalItems": 1,
          "items": [
            {
              "id": "abc123",
              "volumeInfo": {
                "title": "A Piada Infinita",
                "authors": ["David Foster Wallace"],
                "industryIdentifiers": [
                  { "type": "ISBN_10", "identifier": "9897223456" },
                  { "type": "ISBN_13", "identifier": "978-989-722-345-7" }
                ],
                "imageLinks": {
                  "thumbnail": "http://books.google.com/books/content?id=abc123&printsec=frontcover&img=1&zoom=1"
                }
              }
            }
          ]
        }
        """.data(using: .utf8)!

        let parsedWithISBN = OpenLibraryService.parseGoogleBooksJSON(from: jsonWithISBN)
        XCTAssertEqual(parsedWithISBN.count, 1)
        XCTAssertEqual(parsedWithISBN.first?.id, "9789897223457")
        XCTAssertEqual(parsedWithISBN.first?.isbn, "9789897223457")
        XCTAssertEqual(parsedWithISBN.first?.title, "A Piada Infinita")
        XCTAssertEqual(parsedWithISBN.first?.authors, ["David Foster Wallace"])
        XCTAssertEqual(
            parsedWithISBN.first?.coverURL?.absoluteString,
            "https://books.google.com/books/content?id=abc123&printsec=frontcover&img=1&zoom=1"
        )

        let jsonWithoutAuthorOrISBN = """
        {
          "totalItems": 1,
          "items": [
            {
              "id": "vol123",
              "volumeInfo": {
                "title": "Livro Sem Autor"
              }
            }
          ]
        }
        """.data(using: .utf8)!

        let parsedWithoutISBN = OpenLibraryService.parseGoogleBooksJSON(from: jsonWithoutAuthorOrISBN, fallbackISBN: nil)
        XCTAssertEqual(parsedWithoutISBN.count, 1)
        XCTAssertEqual(parsedWithoutISBN.first?.id, "gbooks-vol123")
        XCTAssertEqual(parsedWithoutISBN.first?.isbn, "")
        XCTAssertEqual(parsedWithoutISBN.first?.authors, ["Autor Desconhecido"])

        let emptyJSON = """
        {
          "totalItems": 0,
          "items": []
        }
        """.data(using: .utf8)!
        XCTAssertTrue(OpenLibraryService.parseGoogleBooksJSON(from: emptyJSON).isEmpty)

        let missingItemsJSON = """
        {
          "totalItems": 0
        }
        """.data(using: .utf8)!
        XCTAssertTrue(OpenLibraryService.parseGoogleBooksJSON(from: missingItemsJSON).isEmpty)
    }

    func testBarcodeImageReaderExtractBestISBN() {
        XCTAssertEqual(
            BarcodeImageReader.extractBestISBN(from: ["12345", "978-0-13-235088-4"]),
            "9780132350884"
        )
        XCTAssertEqual(
            BarcodeImageReader.extractBestISBN(from: ["0-201-61622-X", "999"]),
            "020161622X"
        )
        XCTAssertNil(BarcodeImageReader.extractBestISBN(from: ["   ", ""]))
    }

    func testBarcodeImageReaderISBNValidationAndOCRExtraction() {
        XCTAssertTrue(BarcodeImageReader.isValidISBN13("9789895821402"))
        XCTAssertFalse(BarcodeImageReader.isValidISBN13("9789895821409"))
        XCTAssertTrue(BarcodeImageReader.isValidISBN10("020161622X"))
        XCTAssertFalse(BarcodeImageReader.isValidISBN10("0201616221"))

        XCTAssertEqual(
            BarcodeImageReader.extractISBNFromText(["ISBN 978-989-582-140-2"]),
            "9789895821402"
        )
        XCTAssertEqual(
            BarcodeImageReader.extractISBNFromText(["9", "789895 821402"]),
            "9789895821402"
        )
        XCTAssertNil(BarcodeImageReader.extractISBNFromText(["No ISBN here 12345"]))
    }

    func testOnDeviceRecommendationAuthorDiversityAndRotation() {
        let owned = Book(
            id: "owned-1",
            title: "Clean Code",
            authors: ["Robert C. Martin"],
            isbn: "1",
            coverURL: nil,
            status: .read,
            userRating: 5
        )
        let profile = UserTasteProfile.build(from: [owned], reviews: [])

        let candidates = [
            Book(id: "rm-1", title: "Clean Coder", authors: ["Robert C. Martin"], isbn: "2", coverURL: nil),
            Book(id: "rm-2", title: "Clean Architecture", authors: ["Robert C. Martin"], isbn: "3", coverURL: nil),
            Book(id: "rm-3", title: "Agile Principles", authors: ["Robert C. Martin"], isbn: "4", coverURL: nil),
            Book(id: "rm-4", title: "Clean Agile", authors: ["Robert C. Martin"], isbn: "5", coverURL: nil),
            Book(id: "mf-1", title: "Refactoring", authors: ["Martin Fowler"], isbn: "6", coverURL: nil),
            Book(id: "ee-1", title: "Domain-Driven Design", authors: ["Eric Evans"], isbn: "7", coverURL: nil)
        ]

        let firstBatch = OnDeviceRecommendationService.rankCandidates(
            candidates,
            profile: profile,
            limit: 3,
            maxPerAuthor: 1
        )
        XCTAssertEqual(firstBatch.count, 3)
        let martinCount = firstBatch.filter { $0.book.authors.contains("Robert C. Martin") }.count
        XCTAssertEqual(martinCount, 1)

        let excludedIDs = Set(firstBatch.map { $0.book.id })
        let rotatedBatch = OnDeviceRecommendationService.rankCandidates(
            candidates,
            profile: profile,
            limit: 3,
            maxPerAuthor: 1,
            excludingIDs: excludedIDs
        )
        XCTAssertEqual(rotatedBatch.count, 3)
        XCTAssertNotEqual(Set(rotatedBatch.map { $0.book.id }), excludedIDs)
    }

    func testCollaborativeFilteringRecommendations() {
        let eastOfEden = Book(
            id: "isbn-east",
            title: "East of Eden",
            authors: ["John Steinbeck"],
            isbn: "9780140186390",
            coverURL: nil,
            status: .read,
            userRating: 5
        )
        let profile = UserTasteProfile.build(from: [eastOfEden], reviews: [])

        let allReviews = [
            Review(bookId: "isbn-east", bookTitle: "East of Eden", username: "Hugo", content: "Incrível.", rating: 5),
            Review(bookId: "isbn-east", bookTitle: "East of Eden", username: "Maria", content: "Obra-prima.", rating: 5),
            Review(bookId: "isbn-grapes", bookTitle: "The Grapes of Wrath", username: "Maria", content: "Muito bom.", rating: 5),
            Review(bookId: "isbn-cook", bookTitle: "Unrelated Cooking Book", username: "João", content: "Boas receitas.", rating: 5)
        ]

        let candidates = OnDeviceRecommendationService.findCollaborativeCandidates(
            profile: profile,
            allReviews: allReviews,
            currentUsername: "Hugo"
        )

        XCTAssertEqual(candidates.count, 1)
        XCTAssertEqual(candidates.first?.bookId, "isbn-grapes")
        XCTAssertEqual(candidates.first?.bookTitle, "The Grapes of Wrath")
        XCTAssertEqual(candidates.first?.sharedLikedBookTitle, "East of Eden")
    }

    func testGeminiResponseParsing() throws {
        let plainArray = """
        [
          {"title": "The Grapes of Wrath", "author": "John Steinbeck", "reason": "Partilha temas humanos semelhantes a East of Eden."}
        ]
        """
        let parsedPlain = try OnDeviceRecommendationService.parseGeminiRecommendations(from: plainArray)
        XCTAssertEqual(parsedPlain.count, 1)
        XCTAssertEqual(parsedPlain.first?.title, "The Grapes of Wrath")

        let fencedArray = """
        ```json
        [
          {"title": "Stoner", "author": "John Williams", "reason": "Narrativa introspetiva marcante."}
        ]
        ```
        """
        let parsedFenced = try OnDeviceRecommendationService.parseGeminiRecommendations(from: fencedArray)
        XCTAssertEqual(parsedFenced.count, 1)
        XCTAssertEqual(parsedFenced.first?.author, "John Williams")

        let wrappedObject = """
        {
          "recommendations": [
            {"title": "1984", "author": "George Orwell", "reason": "Clássico distópico essencial."}
          ]
        }
        """
        let parsedWrapped = try OnDeviceRecommendationService.parseGeminiRecommendations(from: wrappedObject)
        XCTAssertEqual(parsedWrapped.count, 1)
        XCTAssertEqual(parsedWrapped.first?.title, "1984")
    }
}
