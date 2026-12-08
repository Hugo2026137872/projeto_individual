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
          "covers": [123456],
          "number_of_pages": 464
        }
        """.data(using: .utf8)!

        let parsed = OpenLibraryService.parseEditionJSON(from: json, isbn: "9789895821402")
        XCTAssertNotNil(parsed)
        XCTAssertEqual(parsed?.book.id, "9789895821402")
        XCTAssertEqual(parsed?.book.title, "Livro Exemplo")
        XCTAssertEqual(parsed?.authors, ["Autor Teste"])
        XCTAssertEqual(parsed?.authorKeys, ["/authors/OL123A"])
        XCTAssertEqual(parsed?.book.coverURL?.absoluteString, "https://covers.openlibrary.org/b/id/123456-M.jpg")
        XCTAssertEqual(parsed?.book.source, "Open Library")
        XCTAssertEqual(parsed?.book.displaySource, "Open Library")
        XCTAssertEqual(parsed?.book.totalPages, 464)
    }

    func testBNPDublinCoreXMLParsing() {
        let validXML = """
        <?xml version="1.0" encoding="UTF-8"?>
        <dc xmlns:bn="http://www.bn.pt/standards/metadata/marcxml/1.0/"
            xmlns:dc="http://purl.org/dc/elements/1.1/">
          <dc:title>&#x98;A &#x9c;piada infinita</dc:title>
          <dc:creator>Wallace, David Foster, 1962-2008</dc:creator>
          <dc:format>1198, [2] p., 24 cm</dc:format>
          <dc:identifier>http://rnod.bnportugal.gov.pt/ImagesBN/winlibimg.aspx?skey=&amp;doc=2257829&amp;img=219195&amp;save=true</dc:identifier>
        </dc>
        """.data(using: .utf8)!

        let parsed = OpenLibraryService.parseBNPDublinCoreXML(from: validXML, isbn: "9789895821402")
        XCTAssertNotNil(parsed)
        XCTAssertEqual(parsed?.id, "9789895821402")
        XCTAssertEqual(parsed?.isbn, "9789895821402")
        XCTAssertEqual(parsed?.title, "A piada infinita")
        XCTAssertEqual(parsed?.authors, ["Wallace, David Foster"])
        XCTAssertEqual(
            parsed?.coverURL?.absoluteString,
            "http://rnod.bnportugal.gov.pt/ImagesBN/winlibimg.aspx?skey=&doc=2257829&img=219195&save=true"
        )
        XCTAssertEqual(parsed?.source, "Biblioteca Nacional de Portugal")
        XCTAssertEqual(parsed?.displaySource, "Biblioteca Nacional de Portugal")
        XCTAssertEqual(parsed?.totalPages, 1198)

        let noCreatorXML = """
        <?xml version="1.0" encoding="UTF-8"?>
        <dc>
          <title>Livro Sem Autor</title>
        </dc>
        """.data(using: .utf8)!

        let parsedNoCreator = OpenLibraryService.parseBNPDublinCoreXML(from: noCreatorXML, isbn: "9789720000001")
        XCTAssertNotNil(parsedNoCreator)
        XCTAssertEqual(parsedNoCreator?.authors, ["Autor Desconhecido"])

        let errorXML = """
        <?xml version="1.0" encoding="UTF-8"?>
        <error>ISBN not found</error>
        """.data(using: .utf8)!
        XCTAssertNil(OpenLibraryService.parseBNPDublinCoreXML(from: errorXML, isbn: "9789895821402"))

        let invalidXML = Data("not xml".utf8)
        XCTAssertNil(OpenLibraryService.parseBNPDublinCoreXML(from: invalidXML, isbn: "9789895821402"))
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

    func testLibraryFilterAndSort() {
        let books = [
            Book(id: "1", title: "Os Maias", authors: ["Eça de Queirós"], isbn: "9789720000001", coverURL: nil, status: .read, userRating: 5),
            Book(id: "2", title: "A Piada Infinita", authors: ["David Foster Wallace"], isbn: "9789895821402", coverURL: nil, status: .reading, userRating: nil),
            Book(id: "3", title: "Memorial do Convento", authors: ["José Saramago"], isbn: "9789720000003", coverURL: nil, status: .interested, userRating: 4)
        ]

        let byStatus = LibraryFilterAndSort.apply(books: books, statusFilter: "A ler", searchQuery: "", sortOption: .recent)
        XCTAssertEqual(byStatus.map(\.id), ["2"])

        let byISBN = LibraryFilterAndSort.apply(books: books, statusFilter: "Todos", searchQuery: "9789895821402", sortOption: .recent)
        XCTAssertEqual(byISBN.map(\.id), ["2"])

        let byAuthorQuery = LibraryFilterAndSort.apply(books: books, statusFilter: "Todos", searchQuery: "saramago", sortOption: .recent)
        XCTAssertEqual(byAuthorQuery.map(\.id), ["3"])

        let sortedTitle = LibraryFilterAndSort.apply(books: books, statusFilter: "Todos", searchQuery: "", sortOption: .titleAsc)
        XCTAssertEqual(sortedTitle.map(\.title), ["A Piada Infinita", "Memorial do Convento", "Os Maias"])

        let sortedAuthor = LibraryFilterAndSort.apply(books: books, statusFilter: "Todos", searchQuery: "", sortOption: .authorAsc)
        XCTAssertEqual(sortedAuthor.map(\.id), ["2", "1", "3"])

        let sortedRating = LibraryFilterAndSort.apply(books: books, statusFilter: "Todos", searchQuery: "", sortOption: .ratingDesc)
        XCTAssertEqual(sortedRating.map(\.id), ["1", "3", "2"])

        let sortedStatus = LibraryFilterAndSort.apply(books: books, statusFilter: "Todos", searchQuery: "", sortOption: .status)
        XCTAssertEqual(sortedStatus.map(\.id), ["3", "2", "1"])
    }

    func testBookAndReviewShareFormatting() {
        let book = Book(id: "1", title: "Os Maias", authors: ["Eça de Queirós"], isbn: "9789720000001", coverURL: nil, status: .read, userRating: 5)
        let bookText = BookShareFormatter.bookShareText(for: book, averageRating: 4.5)
        XCTAssertTrue(bookText.contains("Os Maias — Eça de Queirós"))
        XCTAssertTrue(bookText.contains("ISBN: 9789720000001"))
        XCTAssertTrue(bookText.contains("4.5/5"))

        let review = Review(bookId: "1", bookTitle: "Os Maias", username: "Hugo", content: "Clássico obrigatório.", rating: 5)
        let reviewText = BookShareFormatter.reviewShareText(for: review)
        XCTAssertTrue(reviewText.contains("5/5 — Os Maias"))
        XCTAssertTrue(reviewText.contains("Clássico obrigatório."))
        XCTAssertTrue(reviewText.contains("Hugo"))
    }

    func testLibraryExporterCSVAndJSON() throws {
        let books = [
            Book(id: "1", title: "Livro, \"Especial\"", authors: ["Autor A", "Autor B"], isbn: "123", coverURL: nil, status: .read, userRating: 5)
        ]
        let reviews = [
            Review(bookId: "1", bookTitle: "Livro, \"Especial\"", username: "Hugo", content: "Ótimo", rating: 5)
        ]

        let csv = LibraryExporter.makeCSV(books: books)
        XCTAssertTrue(csv.contains("id,title,authors,isbn,status,userRating,coverURL,source,currentPage,totalPages"))
        XCTAssertTrue(csv.contains("\"Livro, \"\"Especial\"\"\""))
        XCTAssertTrue(csv.contains("Autor A; Autor B"))

        let jsonData = try LibraryExporter.makeJSONData(books: books, reviews: reviews, userName: "Hugo")
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let decoded = try decoder.decode(LibraryExporter.ExportPayload.self, from: jsonData)
        XCTAssertEqual(decoded.userName, "Hugo")
        XCTAssertEqual(decoded.books.count, 1)
        XCTAssertEqual(decoded.reviews.count, 1)
    }

    func testLibraryImporterRoundTripCSVAndJSON() throws {
        let books = [
            Book(
                id: "9789895821402",
                title: "A Piada, \"Infinita\"",
                authors: ["David Foster Wallace", "Tradutor Exemplo"],
                isbn: "9789895821402",
                coverURL: URL(string: "https://example.com/cover.jpg"),
                status: .reading,
                userRating: 5,
                source: "Biblioteca Nacional de Portugal",
                currentPage: 450,
                totalPages: 1198
            )
        ]

        let csv = LibraryExporter.makeCSV(books: books)
        let importedFromCSV = try LibraryImporter.parse(data: Data(csv.utf8), fileExtension: "csv")
        XCTAssertEqual(importedFromCSV.count, 1)
        XCTAssertEqual(importedFromCSV.first?.id, "9789895821402")
        XCTAssertEqual(importedFromCSV.first?.title, "A Piada, \"Infinita\"")
        XCTAssertEqual(importedFromCSV.first?.authors, ["David Foster Wallace", "Tradutor Exemplo"])
        XCTAssertEqual(importedFromCSV.first?.status, .reading)
        XCTAssertEqual(importedFromCSV.first?.userRating, 5)
        XCTAssertEqual(importedFromCSV.first?.coverURL?.absoluteString, "https://example.com/cover.jpg")
        XCTAssertEqual(importedFromCSV.first?.source, "Biblioteca Nacional de Portugal")
        XCTAssertEqual(importedFromCSV.first?.currentPage, 450)
        XCTAssertEqual(importedFromCSV.first?.totalPages, 1198)

        let jsonData = try LibraryExporter.makeJSONData(books: books, reviews: [], userName: "Hugo")
        let importedFromJSON = try LibraryImporter.parse(data: jsonData, fileExtension: "json")
        XCTAssertEqual(importedFromJSON.count, 1)
        XCTAssertEqual(importedFromJSON.first?.title, "A Piada, \"Infinita\"")

        let rawBooksData = try JSONEncoder().encode(books)
        let importedFromRawArray = try LibraryImporter.parse(data: rawBooksData, fileExtension: "json")
        XCTAssertEqual(importedFromRawArray.count, 1)
        XCTAssertEqual(importedFromRawArray.first?.id, "9789895821402")

        XCTAssertThrowsError(try LibraryImporter.parse(data: Data("invalid".utf8), fileExtension: "json"))
    }

    func testLibraryCacheStoreSaveLoadAndClear() {
        let suiteName = "booknest_cache_test_\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let books = [
            Book(id: "1", title: "Os Maias", authors: ["Eça de Queirós"], isbn: "9789720000001", coverURL: nil, status: .read, userRating: 5)
        ]
        let reviews = [
            Review(bookId: "1", bookTitle: "Os Maias", username: "Hugo", content: "Excelente", rating: 5)
        ]

        LibraryCacheStore.saveBooks(books, defaults: defaults)
        LibraryCacheStore.saveReviews(reviews, defaults: defaults)
        LibraryCacheStore.saveUserReviews(reviews, defaults: defaults)

        XCTAssertEqual(LibraryCacheStore.loadBooks(defaults: defaults).map(\.id), ["1"])
        XCTAssertEqual(LibraryCacheStore.loadReviews(defaults: defaults).count, 1)
        XCTAssertEqual(LibraryCacheStore.loadUserReviews(defaults: defaults).count, 1)

        LibraryCacheStore.clear(defaults: defaults)
        XCTAssertTrue(LibraryCacheStore.loadBooks(defaults: defaults).isEmpty)
        XCTAssertTrue(LibraryCacheStore.loadReviews(defaults: defaults).isEmpty)
        XCTAssertTrue(LibraryCacheStore.loadUserReviews(defaults: defaults).isEmpty)
    }

    func testBookCoverImageCacheConditionalHeaders() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("booknest_cover_cache_test_\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let cache = BookCoverImageCache(directory: tempDir)
        let imageURL = URL(string: "https://covers.openlibrary.org/b/id/12345-M.jpg")!

        // 1x1 transparent PNG
        let pngBase64 = "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNkYAAAAAYAAjCB0C8AAAAASUVORK5CYII="
        let pngData = Data(base64Encoded: pngBase64)!
        let image = UIImage(data: pngData)!

        let response = HTTPURLResponse(
            url: imageURL,
            statusCode: 200,
            httpVersion: nil,
            headerFields: [
                "ETag": "\"v1\"",
                "Last-Modified": "Wed, 03 Dec 2026 12:00:00 GMT"
            ]
        )!

        cache.store(imageData: pngData, image: image, response: response, for: imageURL)

        XCTAssertNotNil(cache.cachedImage(for: imageURL))
        let request = cache.makeConditionalRequest(for: imageURL)
        XCTAssertEqual(request.value(forHTTPHeaderField: "If-None-Match"), "\"v1\"")
        XCTAssertEqual(request.value(forHTTPHeaderField: "If-Modified-Since"), "Wed, 03 Dec 2026 12:00:00 GMT")

        cache.clear()
        XCTAssertNil(cache.cachedImage(for: imageURL))
        let clearedRequest = cache.makeConditionalRequest(for: imageURL)
        XCTAssertNil(clearedRequest.value(forHTTPHeaderField: "If-None-Match"))
        XCTAssertNil(clearedRequest.value(forHTTPHeaderField: "If-Modified-Since"))
    }

    func testReadingStatsComputationAndGoalProgress() {
        let books = [
            Book(id: "1", title: "Livro 1", authors: ["Autor"], isbn: "1", coverURL: nil, status: .read, userRating: 5),
            Book(id: "2", title: "Livro 2", authors: ["Autor"], isbn: "2", coverURL: nil, status: .read, userRating: 4),
            Book(id: "3", title: "Livro 3", authors: ["Autor"], isbn: "3", coverURL: nil, status: .reading, userRating: nil),
            Book(id: "4", title: "Livro 4", authors: ["Autor"], isbn: "4", coverURL: nil, status: .interested, userRating: nil),
            Book(id: "5", title: "Livro 5", authors: ["Autor"], isbn: "5", coverURL: nil, status: .dropped, userRating: 2)
        ]

        let stats = ReadingStats.compute(books: books, userReviews: [])
        XCTAssertEqual(stats.totalBooks, 5)
        XCTAssertEqual(stats.readCount, 2)
        XCTAssertEqual(stats.readingCount, 1)
        XCTAssertEqual(stats.interestedCount, 1)
        XCTAssertEqual(stats.droppedCount, 1)
        XCTAssertEqual(stats.averageRating ?? 0, 11.0 / 3.0, accuracy: 0.001)
        XCTAssertEqual(stats.ratingDistribution.first(where: { $0.stars == 5 })?.count, 1)
        XCTAssertEqual(stats.ratingDistribution.first(where: { $0.stars == 4 })?.count, 1)
        XCTAssertEqual(stats.ratingDistribution.first(where: { $0.stars == 3 })?.count, 0)
        XCTAssertEqual(stats.ratingDistribution.first(where: { $0.stars == 2 })?.count, 1)

        XCTAssertEqual(stats.goalProgress(target: 4), 0.5, accuracy: 0.001)
        XCTAssertEqual(stats.goalProgress(target: 1), 1.0, accuracy: 0.001)
    }

    func testBookReadingProgressPercentageAndBadge() {
        let halfRead = Book(
            id: "1",
            title: "Livro",
            authors: ["Autor"],
            isbn: "1",
            coverURL: nil,
            status: .reading,
            currentPage: 150,
            totalPages: 300
        )
        XCTAssertEqual(halfRead.readingProgressPercentage, 50)
        XCTAssertEqual(halfRead.statusBadgeText, "A ler · 50%")

        let clamped = Book(
            id: "2",
            title: "Livro 2",
            authors: ["Autor"],
            isbn: "2",
            coverURL: nil,
            status: .reading,
            currentPage: 500,
            totalPages: 300
        )
        XCTAssertEqual(clamped.readingProgressPercentage, 100)
        XCTAssertEqual(clamped.statusBadgeText, "A ler · 100%")

        let finished = Book(
            id: "3",
            title: "Livro 3",
            authors: ["Autor"],
            isbn: "3",
            coverURL: nil,
            status: .read,
            currentPage: 150,
            totalPages: 300
        )
        XCTAssertEqual(finished.statusBadgeText, "Lido")
    }

    func testExtractDescriptionFromOpenLibraryJSON() {
        let stringJSON: [String: Any] = [
            "description": "  Um clássico da literatura com [ligação](https://example.com) incluída.\n\n\n\nSegundo parágrafo.  "
        ]
        XCTAssertEqual(
            OpenLibraryService.extractDescription(from: stringJSON),
            "Um clássico da literatura com ligação incluída.\n\nSegundo parágrafo."
        )

        let dictJSON: [String: Any] = [
            "description": [
                "type": "/type/text",
                "value": "Descrição em formato objeto."
            ]
        ]
        XCTAssertEqual(
            OpenLibraryService.extractDescription(from: dictJSON),
            "Descrição em formato objeto."
        )

        let emptyJSON: [String: Any] = [
            "description": "   \n  "
        ]
        XCTAssertNil(OpenLibraryService.extractDescription(from: emptyJSON))
        XCTAssertNil(OpenLibraryService.extractDescription(from: [:]))
    }
}
