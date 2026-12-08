import SwiftUI

enum LibrarySortOption: String, CaseIterable, Identifiable {
    case recent = "Mais recentes"
    case titleAsc = "Título (A–Z)"
    case authorAsc = "Autor (A–Z)"
    case ratingDesc = "Melhor avaliação"
    case status = "Estado de leitura"

    var id: String { rawValue }
}

enum LibraryFilterAndSort {
    static func apply(
        books: [Book],
        statusFilter: String,
        searchQuery: String,
        sortOption: LibrarySortOption
    ) -> [Book] {
        var filtered = statusFilter == "Todos"
            ? books
            : books.filter { $0.status.rawValue == statusFilter }

        let trimmedQuery = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedQuery.isEmpty {
            filtered = filtered.filter { book in
                book.title.localizedCaseInsensitiveContains(trimmedQuery)
                    || book.authors.joined(separator: " ").localizedCaseInsensitiveContains(trimmedQuery)
                    || book.isbn.localizedCaseInsensitiveContains(trimmedQuery)
            }
        }

        switch sortOption {
        case .recent:
            return filtered
        case .titleAsc:
            return filtered.sorted {
                $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending
            }
        case .authorAsc:
            return filtered.sorted { lhs, rhs in
                let lhsAuthor = lhs.authors.first ?? ""
                let rhsAuthor = rhs.authors.first ?? ""
                let cmp = lhsAuthor.localizedCaseInsensitiveCompare(rhsAuthor)
                if cmp == .orderedSame {
                    return lhs.title.localizedCaseInsensitiveCompare(rhs.title) == .orderedAscending
                }
                return cmp == .orderedAscending
            }
        case .ratingDesc:
            return filtered.sorted { lhs, rhs in
                let lhsRating = lhs.userRating ?? -1
                let rhsRating = rhs.userRating ?? -1
                if lhsRating == rhsRating {
                    return lhs.title.localizedCaseInsensitiveCompare(rhs.title) == .orderedAscending
                }
                return lhsRating > rhsRating
            }
        case .status:
            let order = Dictionary(uniqueKeysWithValues: ReadingStatus.allCases.enumerated().map { ($1, $0) })
            return filtered.sorted { lhs, rhs in
                let lhsRank = order[lhs.status] ?? Int.max
                let rhsRank = order[rhs.status] ?? Int.max
                if lhsRank == rhsRank {
                    return lhs.title.localizedCaseInsensitiveCompare(rhs.title) == .orderedAscending
                }
                return lhsRank < rhsRank
            }
        }
    }
}

enum BookShareFormatter {
    static func bookShareText(for book: Book, averageRating: Double? = nil) -> String {
        let authorsText = book.authors.isEmpty
            ? "Autor desconhecido"
            : book.authors.joined(separator: ", ")
        var lines = ["📚 \(book.title) — \(authorsText)"]
        let cleanISBN = book.isbn.trimmingCharacters(in: .whitespacesAndNewlines)
        if !cleanISBN.isEmpty {
            lines.append("ISBN: \(cleanISBN)")
        }
        if let averageRating {
            lines.append(String(format: "Avaliação: %.1f/5 ⭐", averageRating))
        } else if let userRating = book.userRating {
            lines.append("Avaliação: \(userRating)/5 ⭐")
        }
        lines.append("Partilhado via BookNest")
        return lines.joined(separator: "\n")
    }

    static func reviewShareText(for review: Review) -> String {
        let header: String
        if let title = review.bookTitle, !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            header = "⭐ \(review.rating)/5 — \(title)"
        } else {
            header = "⭐ \(review.rating)/5"
        }
        return "\(header)\n\"\(review.content)\"\n— \(review.username) (via BookNest)"
    }
}

// MARK: - Aba 4: Biblioteca
struct BibliotecaView: View {
    @EnvironmentObject var libraryManager: LibraryManager
    @State private var filtroSelecionado = "Todos"
    @State private var textoPesquisa = ""
    @State private var ordenacao: LibrarySortOption = .recent
    @State private var mostrarScanner = false
    @State private var bookPendingRemoval: Book? = nil

    let filtros = ["Todos", "Com interesse", "A ler", "Lido", "Desisti de ler"]

    var livrosFiltrados: [Book] {
        LibraryFilterAndSort.apply(
            books: libraryManager.books,
            statusFilter: filtroSelecionado,
            searchQuery: textoPesquisa,
            sortOption: ordenacao
        )
    }

    private var removalDialogPresented: Binding<Bool> {
        Binding(
            get: { bookPendingRemoval != nil },
            set: { if !$0 { bookPendingRemoval = nil } }
        )
    }

    private var emptyListMessage: String {
        let trimmed = textoPesquisa.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty {
            return "Nenhum livro encontrado para \"\(textoPesquisa)\"."
        }
        return filtroSelecionado == "Todos"
            ? "A tua biblioteca está vazia. Adiciona livros!"
            : "Nenhum livro com este estado."
    }

    var body: some View {
        NavigationStack(path: $libraryManager.libraryPath) {
            VStack {
                searchBar
                statusFiltersBar

                if let errorMessage = libraryManager.errorMessage {
                    errorBanner(errorMessage)
                }

                booksList
            }
            .navigationTitle("Biblioteca")
            .navigationDestination(for: Book.self) { livro in
                LibraryBookDetailView(book: livro)
            }
            .toolbar {
                ToolbarItemGroup(placement: .navigationBarTrailing) {
                    Menu {
                        Picker("Ordenar por", selection: $ordenacao) {
                            ForEach(LibrarySortOption.allCases) { option in
                                Text(option.rawValue).tag(option)
                            }
                        }
                    } label: {
                        Image(systemName: "arrow.up.arrow.down")
                    }
                    .accessibilityLabel("Ordenar biblioteca")

                    Button {
                        mostrarScanner = true
                    } label: {
                        Image(systemName: "plus")
                    }
                    .accessibilityLabel("Adicionar livro")
                }
            }
            .sheet(isPresented: $mostrarScanner) {
                ScanContainerView()
            }
            .task {
                await libraryManager.refreshBooks()
            }
        }
    }

    @ViewBuilder
    private var searchBar: some View {
        HStack {
            Image(systemName: "magnifyingglass")
                .foregroundColor(.secondary)

            TextField("Pesquisar por título, autor ou ISBN...", text: $textoPesquisa)
                .autocorrectionDisabled()
                .submitLabel(.search)

            if !textoPesquisa.isEmpty {
                Button {
                    textoPesquisa = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundColor(.secondary)
                }
                .accessibilityLabel("Limpar pesquisa")
            }
        }
        .padding()
        .background(Color(UIColor.secondarySystemBackground))
        .cornerRadius(12)
        .padding(.horizontal)
    }

    @ViewBuilder
    private var statusFiltersBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack {
                ForEach(filtros, id: \.self) { filtro in
                    Button {
                        filtroSelecionado = filtro
                        Haptics.selection()
                    } label: {
                        Text(filtro)
                            .padding(.horizontal, 16)
                            .padding(.vertical, 8)
                            .frame(minHeight: 36)
                            .background(filtroSelecionado == filtro ? Color.bookNestButtonTint : Color(UIColor.secondarySystemBackground))
                            .foregroundColor(filtroSelecionado == filtro ? .white : .primary)
                            .cornerRadius(20)
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(filtroSelecionado == filtro ? .isSelected : [])
                }
            }
            .padding(.horizontal)
        }
    }

    @ViewBuilder
    private func errorBanner(_ message: String) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundColor(.orange)
            Text(message)
                .font(.caption)
                .foregroundColor(.primary)
            Spacer()
            Button("Tentar") {
                Task { await libraryManager.loadInitialData() }
            }
            .font(.caption.bold())
        }
        .padding(10)
        .background(Color.orange.opacity(0.12))
        .cornerRadius(10)
        .padding(.horizontal)
    }

    @ViewBuilder
    private var booksList: some View {
        List {
            if libraryManager.isLoadingData && libraryManager.books.isEmpty {
                HStack {
                    Spacer()
                    ProgressView("A sincronizar biblioteca...")
                    Spacer()
                }
                .listRowSeparator(.hidden)
            } else if livrosFiltrados.isEmpty {
                Text(emptyListMessage)
                    .foregroundColor(.secondary)
                    .padding()
                    .listRowSeparator(.hidden)
            } else {
                ForEach(livrosFiltrados) { livro in
                    libraryRow(for: livro)
                }
            }
        }
        .listStyle(.plain)
        .scrollDismissesKeyboard(.interactively)
        .refreshable {
            await libraryManager.loadInitialData()
        }
        .confirmationDialog(
            "Remover \"\(bookPendingRemoval?.title ?? "")\" da biblioteca?",
            isPresented: removalDialogPresented,
            titleVisibility: .visible
        ) {
            Button("Remover", role: .destructive) {
                if let book = bookPendingRemoval {
                    libraryManager.removeBook(bookId: book.id)
                    Haptics.warning()
                }
                bookPendingRemoval = nil
            }
            Button("Cancelar", role: .cancel) {
                bookPendingRemoval = nil
            }
        } message: {
            Text("O livro e o seu estado de leitura serão removidos da tua conta.")
        }
    }

    @ViewBuilder
    private func libraryRow(for livro: Book) -> some View {
        NavigationLink(value: livro) {
            HStack(spacing: 12) {
                BookCoverView(url: livro.coverURL, width: 50, height: 75, cornerRadius: 8)

                VStack(alignment: .leading, spacing: 4) {
                    Text(livro.title)
                        .font(.headline)
                        .lineLimit(2)
                    Text(livro.authors.first ?? "Autor desconhecido")
                        .font(.subheadline)
                        .foregroundColor(.secondary)
                        .lineLimit(1)
                }

                Spacer()

                Text(livro.statusBadgeText)
                    .font(.caption)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Color.bookNestAccent.opacity(0.1))
                    .foregroundColor(.bookNestAccent)
                    .cornerRadius(8)
            }
            .accessibilityElement(children: .combine)
        }
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            Button(role: .destructive) {
                bookPendingRemoval = livro
            } label: {
                Label("Remover", systemImage: "trash")
            }
        }
        .swipeActions(edge: .leading) {
            if livro.status != .read {
                Button {
                    libraryManager.updateStatus(for: livro.id, status: .read)
                    Haptics.success()
                } label: {
                    Label("Lido", systemImage: "checkmark.circle")
                }
                .tint(.bookNestButtonTint)
            }
        }
        .contextMenu {
            ForEach(ReadingStatus.allCases, id: \.self) { status in
                Button {
                    libraryManager.updateStatus(for: livro.id, status: status)
                    Haptics.selection()
                } label: {
                    if livro.status == status {
                        Label(status.rawValue, systemImage: "checkmark")
                    } else {
                        Text(status.rawValue)
                    }
                }
            }

            Divider()

            ShareLink(item: BookShareFormatter.bookShareText(for: livro)) {
                Label("Partilhar", systemImage: "square.and.arrow.up")
            }

            Button(role: .destructive) {
                bookPendingRemoval = livro
            } label: {
                Label("Remover da biblioteca", systemImage: "trash")
            }
        }
    }
}

// MARK: - Vista de Gestão do Livro na Biblioteca
struct LibraryBookDetailView: View {
    @EnvironmentObject var libraryManager: LibraryManager
    @Environment(\.dismiss) var dismiss
    var book: Book
    @State private var editingReview: Review? = nil
    @State private var showRemoveConfirmation = false
    @State private var currentPageText: String = ""
    @State private var isLoadingTotalPages = false
    @FocusState private var isPageFieldFocused: Bool

    var currentBook: Book {
        libraryManager.books.first(where: { $0.id == book.id }) ?? book
    }

    private var bookReviews: [Review] {
        libraryManager.reviewsFor(book: currentBook)
    }

    private var averageRating: Double? {
        guard !bookReviews.isEmpty else { return nil }
        let total = bookReviews.reduce(0) { $0 + $1.rating }
        return Double(total) / Double(bookReviews.count)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                HStack(spacing: 16) {
                    BookCoverView(url: currentBook.coverURL, width: 80, height: 120, cornerRadius: 8)

                    VStack(alignment: .leading, spacing: 6) {
                        Text(currentBook.title)
                            .font(.title3)
                            .bold()
                        Text(currentBook.authors.joined(separator: ", "))
                            .font(.subheadline)
                            .foregroundColor(.secondary)

                        HStack(spacing: 4) {
                            if let averageRating {
                                StarRatingView(rating: averageRating, font: .caption)
                                Text(String(format: "%.1f (%d)", averageRating, bookReviews.count))
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                            } else {
                                StarRatingView(rating: 0, font: .caption)
                                Text("Sem avaliações")
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                            }
                        }

                        Text("Fonte: \(currentBook.displaySource)")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                }

                BookSynopsisView(book: currentBook)

                VStack(alignment: .leading, spacing: 12) {
                    Text("Estado de leitura")
                        .font(.headline)

                    VStack(spacing: 0) {
                        ForEach(ReadingStatus.allCases, id: \.self) { status in
                            Button(action: {
                                libraryManager.updateStatus(for: currentBook.id, status: status)
                                Haptics.selection()
                            }) {
                                HStack(spacing: 12) {
                                    Image(systemName: currentBook.status == status ? "largecircle.fill.circle" : "circle")
                                        .foregroundColor(currentBook.status == status ? .bookNestAccent : .secondary)

                                    Image(systemName: iconForStatus(status))
                                        .foregroundColor(.primary)
                                        .frame(width: 20)

                                    Text(status.rawValue)
                                        .foregroundColor(.primary)

                                    Spacer()
                                }
                                .padding()
                                .background(currentBook.status == status ? Color.bookNestAccent.opacity(0.08) : Color.clear)
                            }
                            .accessibilityAddTraits(currentBook.status == status ? .isSelected : [])
                            if status != ReadingStatus.allCases.last {
                                Divider()
                            }
                        }
                    }
                    .background(Color(UIColor.secondarySystemBackground))
                    .cornerRadius(12)
                }

                if currentBook.status == .reading {
                    readingProgressSection
                }

                VStack(spacing: 0) {
                    NavigationLink(destination: WriteReviewView(book: currentBook)) {
                        HStack {
                            Image(systemName: "star")
                            Text("Avaliar e comentar")
                            Spacer()
                            Image(systemName: "chevron.right").foregroundColor(.secondary)
                        }
                        .padding()
                        .foregroundColor(.primary)
                    }

                    Divider()

                    Button(action: {
                        showRemoveConfirmation = true
                    }) {
                        HStack {
                            Image(systemName: "trash")
                            Text("Remover da biblioteca")
                            Spacer()
                        }
                        .padding()
                        .foregroundColor(.red)
                    }
                    .confirmationDialog(
                        "Remover \"\(currentBook.title)\" da biblioteca?",
                        isPresented: $showRemoveConfirmation,
                        titleVisibility: .visible
                    ) {
                        Button("Remover", role: .destructive) {
                            libraryManager.removeBook(bookId: currentBook.id)
                            Haptics.warning()
                            dismiss()
                        }
                        Button("Cancelar", role: .cancel) {}
                    } message: {
                        Text("O livro e o seu estado de leitura serão removidos da tua conta.")
                    }
                }
                .background(Color(UIColor.secondarySystemBackground))
                .cornerRadius(12)

                let reviewsToShow = bookReviews
                if !reviewsToShow.isEmpty {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Avaliações e críticas (\(reviewsToShow.count))")
                            .font(.headline)
                            .padding(.top, 8)

                        ForEach(reviewsToShow) { review in
                            ReviewCardView(
                                review: review,
                                onEdit: { editingReview = review },
                                onDelete: {
                                    Task { await libraryManager.deleteReview(review) }
                                }
                            )
                        }
                    }
                }
            }
            .padding()
        }
        .scrollDismissesKeyboard(.interactively)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                ShareLink(item: BookShareFormatter.bookShareText(for: currentBook, averageRating: averageRating)) {
                    Image(systemName: "square.and.arrow.up")
                }
                .accessibilityLabel("Partilhar livro")
            }
        }
        .onAppear {
            syncPageFields()
        }
        .onChange(of: currentBook.currentPage) { _ in
            syncPageFields()
        }
        .task(id: book.id) {
            await libraryManager.refreshBookDetails(book: currentBook)
            if currentBook.totalPages == nil {
                isLoadingTotalPages = true
                await libraryManager.ensureTotalPages(for: currentBook.id)
                isLoadingTotalPages = false
            }
        }
        .sheet(item: $editingReview) { review in
            NavigationStack {
                WriteReviewView(book: currentBook, existingReview: review)
                    .toolbar {
                        ToolbarItem(placement: .navigationBarLeading) {
                            Button("Cancelar") { editingReview = nil }
                        }
                    }
            }
        }
    }

    func iconForStatus(_ status: ReadingStatus) -> String {
        switch status {
        case .interested: return "heart"
        case .reading: return "book"
        case .read: return "checkmark.circle"
        case .dropped: return "xmark.circle"
        }
    }

    @ViewBuilder
    private var readingProgressSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Progresso de leitura")
                    .font(.headline)
                Spacer()
                if let pct = currentBook.readingProgressPercentage {
                    Text("\(pct)%")
                        .font(.subheadline.bold())
                        .foregroundColor(.bookNestAccent)
                }
            }

            if let pct = currentBook.readingProgressPercentage, let total = currentBook.totalPages {
                ProgressView(value: Double(pct), total: 100)
                    .tint(.bookNestAccent)
                Text("Página \(currentBook.currentPage ?? 0) de \(total)")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }

            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Página atual")
                        .font(.caption)
                        .foregroundColor(.secondary)
                    TextField("0", text: $currentPageText)
                        .keyboardType(.numberPad)
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 110)
                        .focused($isPageFieldFocused)
                }

                VStack(alignment: .leading, spacing: 4) {
                    Text("Total do livro")
                        .font(.caption)
                        .foregroundColor(.secondary)
                    if let total = currentBook.totalPages {
                        Text("\(total) páginas")
                            .font(.subheadline.bold())
                            .padding(.vertical, 6)
                    } else if isLoadingTotalPages {
                        ProgressView()
                            .padding(.vertical, 6)
                    } else {
                        Text("Indisponível na API")
                            .font(.caption)
                            .foregroundColor(.secondary)
                            .padding(.vertical, 6)
                    }
                }
                Spacer()
            }

            Button {
                saveReadingProgress()
            } label: {
                Text("Guardar progresso")
                    .font(.subheadline.bold())
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
            }
            .buttonStyle(.borderedProminent)
            .tint(.bookNestButtonTint)
        }
        .padding()
        .background(Color(UIColor.secondarySystemBackground))
        .cornerRadius(12)
    }

    private func syncPageFields() {
        currentPageText = currentBook.currentPage.map(String.init) ?? ""
    }

    private func saveReadingProgress() {
        let currentDigits = currentPageText.filter(\.isNumber)
        let parsedCurrent = currentDigits.isEmpty ? nil : Int(currentDigits)

        libraryManager.updateReadingProgress(
            for: currentBook.id,
            currentPage: parsedCurrent,
            totalPages: currentBook.totalPages
        )
        Haptics.success()
        isPageFieldFocused = false
    }
}

// MARK: - Vistas Auxiliares (Scanner e Detalhes)
struct ScanContainerView: View {
    @EnvironmentObject var libraryManager: LibraryManager
    @Environment(\.dismiss) var dismiss
    @State private var isShowingScanner = false
    @State private var scannedISBN: String?
    @State private var manualISBN: String = ""
    @State private var isFetching = false
    @State private var fetchStatusMessage = "A pesquisar livro..."
    @State private var foundBook: Book?
    @State private var searchError: String? = nil
    @ScaledMetric(relativeTo: .largeTitle) private var heroIconSize: CGFloat = 72

    private let openLibraryService = OpenLibraryService()

    var body: some View {
        NavigationStack {
            VStack(spacing: 20) {
                if let book = foundBook {
                    BookDetailView(book: book, onCloseParent: { dismiss() })

                    Button("Pesquisar outro livro") {
                        foundBook = nil
                        manualISBN = ""
                        scannedISBN = nil
                        searchError = nil
                    }
                    .padding(.top)
                } else {
                    Image(systemName: "text.book.closed")
                        .font(.system(size: heroIconSize))
                        .foregroundColor(.bookNestAccent)
                        .accessibilityHidden(true)
                        .padding(.bottom, 10)

                    VStack(spacing: 12) {
                        Text("Insira o ISBN manualmente:")
                            .font(.headline)

                        TextField("Ex: 9780132350884", text: $manualISBN)
                            .textFieldStyle(.roundedBorder)
                            .keyboardType(.numbersAndPunctuation)
                            .autocorrectionDisabled()
                            .submitLabel(.search)
                            .onSubmit {
                                let cleanISBN = OpenLibraryService.normalizeISBN(manualISBN)
                                if !cleanISBN.isEmpty && !isFetching {
                                    Task { await fetchBookData(isbn: cleanISBN) }
                                }
                            }
                            .padding(.horizontal)

                        Button("Pesquisar") {
                            let cleanISBN = OpenLibraryService.normalizeISBN(manualISBN)
                            if !cleanISBN.isEmpty {
                                Task { await fetchBookData(isbn: cleanISBN) }
                            }
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(.bookNestButtonTint)
                        .disabled(OpenLibraryService.normalizeISBN(manualISBN).isEmpty || isFetching)

                        if let searchError {
                            Text(searchError)
                                .font(.caption)
                                .foregroundColor(.red)
                                .multilineTextAlignment(.center)
                                .padding(.horizontal)
                        }
                    }
                    .padding()
                    .background(Color(UIColor.secondarySystemBackground))
                    .cornerRadius(12)
                    .padding(.horizontal)

                    Text("OU")
                        .font(.subheadline)
                        .foregroundColor(.secondary)
                        .padding(.vertical, 8)

                    Button(action: {
                        isShowingScanner = true
                    }) {
                        Label("Abrir Câmara", systemImage: "barcode.viewfinder")
                    }
                    .buttonStyle(.bordered)
                }
                Spacer()
            }
            .navigationTitle("Adicionar Livro")
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("Fechar") {
                        dismiss()
                    }
                }
            }
            .sheet(isPresented: $isShowingScanner) {
                BarcodeScannerView(scannedISBN: $scannedISBN)
            }
            .onChange(of: scannedISBN) { isbn in
                if let isbn = isbn {
                    manualISBN = isbn
                    Task { await fetchBookData(isbn: isbn) }
                }
            }
            .overlay {
                if isFetching {
                    ProgressView(fetchStatusMessage)
                        .padding()
                        .background(Color(UIColor.systemBackground).opacity(0.9))
                        .cornerRadius(10)
                }
            }
        }
    }

    @MainActor
    func fetchBookData(isbn: String) async {
        isFetching = true
        fetchStatusMessage = "A pesquisar livro..."
        searchError = nil
        do {
            let book = try await openLibraryService.fetchBookBy(isbn: isbn) { status in
                fetchStatusMessage = status
            }
            if let book {
                foundBook = book
            } else {
                searchError = "Nenhum livro encontrado para o ISBN \(isbn)."
            }
        } catch {
            searchError = "Erro ao pesquisar ISBN: \(error.localizedDescription)"
        }
        isFetching = false
    }
}

struct BookSynopsisView: View {
    let book: Book

    @State private var synopsis: String? = nil
    @State private var isLoading = true
    @State private var isExpanded = false

    private var isLongSynopsis: Bool {
        guard let synopsis else { return false }
        return synopsis.count > 220 || synopsis.components(separatedBy: .newlines).count > 4
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let synopsis {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Sinopse")
                        .font(.headline)

                    Text(synopsis)
                        .font(.subheadline)
                        .foregroundColor(.secondary)
                        .lineLimit(isExpanded ? nil : 4)
                        .fixedSize(horizontal: false, vertical: true)

                    if isLongSynopsis {
                        Button(action: {
                            withAnimation(.easeInOut(duration: 0.2)) {
                                isExpanded.toggle()
                            }
                        }) {
                            Text(isExpanded ? "Ver menos" : "Ver mais")
                                .font(.subheadline.weight(.medium))
                                .foregroundColor(.bookNestAccent)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding()
                .background(Color(UIColor.secondarySystemBackground))
                .cornerRadius(12)
            } else if isLoading {
                HStack(spacing: 10) {
                    ProgressView()
                        .controlSize(.small)
                    Text("A carregar sinopse...")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding()
                .background(Color(UIColor.secondarySystemBackground))
                .cornerRadius(12)
            }
        }
        .task(id: book.id) {
            isLoading = true
            isExpanded = false
            let fetched = await OpenLibraryService().fetchSynopsis(for: book)
            guard !Task.isCancelled else { return }
            synopsis = fetched
            isLoading = false
        }
    }
}

struct BookDetailView: View {
    @EnvironmentObject var libraryManager: LibraryManager
    var book: Book
    var onCloseParent: (() -> Void)? = nil

    @State private var mostrarSucesso = false
    @State private var isLoadingReviews = false
    @State private var isAddingBook = false
    @State private var addBookError: String? = nil
    @State private var editingReview: Review? = nil
    @Environment(\.dismiss) var dismiss

    var livroJaAdicionado: Bool {
        libraryManager.containsBook(book)
    }

    private var bookReviews: [Review] {
        libraryManager.reviewsFor(book: book)
    }

    private var averageRating: Double? {
        guard !bookReviews.isEmpty else { return nil }
        let total = bookReviews.reduce(0) { $0 + $1.rating }
        return Double(total) / Double(bookReviews.count)
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                BookCoverView(url: book.coverURL, width: nil, height: 250, cornerRadius: 12, contentMode: .fit)
                    .shadow(radius: 5)

                Text(book.title)
                    .font(.title2)
                    .bold()
                    .multilineTextAlignment(.center)

                Text(book.authors.joined(separator: ", "))
                    .font(.title3)
                    .foregroundColor(.secondary)

                HStack(spacing: 4) {
                    if let averageRating {
                        StarRatingView(rating: averageRating, font: .subheadline)
                        Text(String(format: "%.1f (%d)", averageRating, bookReviews.count))
                            .foregroundColor(.secondary)
                            .font(.subheadline)
                    } else {
                        StarRatingView(rating: 0, font: .subheadline)
                        Text("Sem avaliações")
                            .foregroundColor(.secondary)
                            .font(.subheadline)
                    }
                }

                BookSynopsisView(book: book)

                VStack(alignment: .leading, spacing: 8) {
                    Text("Detalhes do livro")
                        .font(.headline)
                    if !book.isbn.isEmpty {
                        Text("ISBN: \(book.isbn)")
                            .font(.subheadline)
                            .foregroundColor(.secondary)
                    }
                    Text("Dados obtidos através de: \(book.displaySource). Adiciona este livro à tua biblioteca para acompanhar o progresso de leitura.")
                        .font(.subheadline)
                        .foregroundColor(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.top)

                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Text("Avaliações e críticas (\(bookReviews.count))")
                            .font(.headline)
                        Spacer()
                        NavigationLink(destination: WriteReviewView(book: book)) {
                            Text("Escrever crítica")
                                .font(.subheadline)
                                .foregroundColor(.bookNestAccent)
                        }
                    }

                    if isLoadingReviews && bookReviews.isEmpty {
                        HStack {
                            Spacer()
                            ProgressView("A carregar críticas...")
                            Spacer()
                        }
                        .padding(.vertical, 8)
                    } else if bookReviews.isEmpty {
                        Text("Ainda não existem críticas para este livro. Sê o primeiro a avaliar!")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    } else {
                        ForEach(bookReviews) { review in
                            ReviewCardView(
                                review: review,
                                onEdit: { editingReview = review },
                                onDelete: {
                                    Task { await libraryManager.deleteReview(review) }
                                }
                            )
                        }
                    }
                }
                .padding(.top, 8)

                Spacer(minLength: 30)

                if let addBookError {
                    Text(addBookError)
                        .font(.footnote)
                        .foregroundColor(.red)
                        .multilineTextAlignment(.center)
                }

                if livroJaAdicionado {
                    Button(action: {}) {
                        Label("Já está na tua biblioteca", systemImage: "checkmark")
                            .font(.headline)
                            .frame(maxWidth: .infinity)
                            .padding()
                    }
                    .buttonStyle(.bordered)
                    .disabled(true)
                } else {
                    Button(action: {
                        Task { await addBookToLibrary() }
                    }) {
                        HStack {
                            if isAddingBook {
                                ProgressView()
                                    .tint(.white)
                            } else {
                                Text("Adicionar à biblioteca")
                                    .font(.headline)
                            }
                        }
                        .frame(maxWidth: .infinity)
                        .padding()
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.bookNestButtonTint)
                    .disabled(isAddingBook)
                }
            }
            .padding()
        }
        .navigationTitle("Detalhes")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                ShareLink(item: BookShareFormatter.bookShareText(for: book, averageRating: averageRating)) {
                    Image(systemName: "square.and.arrow.up")
                }
                .accessibilityLabel("Partilhar livro")
            }
        }
        .task(id: book.id) {
            await loadBookReviews()
        }
        .fullScreenCover(isPresented: $mostrarSucesso) {
            EcraSucessoView(tituloLivro: book.title, onGoToLibrary: onCloseParent)
        }
        .sheet(item: $editingReview) { review in
            NavigationStack {
                WriteReviewView(book: book, existingReview: review)
                    .toolbar {
                        ToolbarItem(placement: .navigationBarLeading) {
                            Button("Cancelar") { editingReview = nil }
                        }
                    }
            }
        }
    }

    @MainActor
    private func addBookToLibrary() async {
        isAddingBook = true
        addBookError = nil
        let added = await libraryManager.addBook(book)
        isAddingBook = false
        if added {
            Haptics.success()
            mostrarSucesso = true
        } else {
            Haptics.error()
            addBookError = libraryManager.errorMessage ?? "Não foi possível adicionar o livro."
        }
    }

    @MainActor
    private func loadBookReviews() async {
        isLoadingReviews = true
        _ = await libraryManager.fetchReviewsForBook(book)
        isLoadingReviews = false
    }
}

// MARK: - Vista de Sucesso
struct EcraSucessoView: View {
    @EnvironmentObject var libraryManager: LibraryManager
    var tituloLivro: String
    var onGoToLibrary: (() -> Void)? = nil
    @Environment(\.dismiss) var dismiss
    @ScaledMetric(relativeTo: .largeTitle) private var iconSize: CGFloat = 50
    @ScaledMetric(relativeTo: .title) private var badgeSize: CGFloat = 30

    var body: some View {
        VStack(spacing: 24) {
            Spacer()

            ZStack {
                Circle()
                    .fill(Color.bookNestAccent.opacity(0.1))
                    .frame(width: 120, height: 120)
                Image(systemName: "book.closed.fill")
                    .font(.system(size: iconSize))
                    .foregroundColor(.bookNestAccent)

                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: badgeSize))
                    .foregroundColor(.bookNestAccent)
                    .offset(x: 30, y: 30)
            }
            .accessibilityHidden(true)
            .onAppear {
                Haptics.success()
            }

            Text("Livro adicionado à tua biblioteca!")
                .font(.title2)
                .bold()
                .multilineTextAlignment(.center)

            Text("O '\(tituloLivro)' foi adicionado à tua biblioteca.")
                .foregroundColor(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal)

            Spacer()

            VStack(spacing: 12) {
                Button(action: {
                    libraryManager.selectedTab = 3
                    dismiss()
                    onGoToLibrary?()
                }) {
                    Text("Ver na biblioteca")
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .padding()
                }
                .buttonStyle(.borderedProminent)
                .tint(.bookNestButtonTint)

                Button(action: {
                    dismiss()
                }) {
                    Text("Continuar a explorar")
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .padding()
                }
                .buttonStyle(.bordered)
                .foregroundColor(.primary)
            }
            .padding(.horizontal)
            .padding(.bottom, 20)
        }
    }
}

// MARK: - Vista de Escrever / Editar Avaliação e Crítica
struct WriteReviewView: View {
    @EnvironmentObject var libraryManager: LibraryManager
    @Environment(\.dismiss) var dismiss
    var book: Book
    var existingReview: Review?

    @State private var rating: Int
    @State private var comment: String
    @State private var isSubmitting = false
    @State private var submitError: String? = nil
    private let maxCharacters = 500

    init(book: Book, existingReview: Review? = nil) {
        self.book = book
        self.existingReview = existingReview
        _rating = State(initialValue: existingReview?.rating ?? 4)
        _comment = State(initialValue: existingReview?.content ?? "")
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                HStack(spacing: 16) {
                    BookCoverView(url: book.coverURL, width: 70, height: 105, cornerRadius: 8)

                    VStack(alignment: .leading, spacing: 6) {
                        Text(book.title)
                            .font(.headline)
                        Text(book.authors.joined(separator: ", "))
                            .font(.subheadline)
                            .foregroundColor(.secondary)
                    }
                }

                VStack(alignment: .leading, spacing: 10) {
                    Text("Avaliação")
                        .font(.headline)

                    HStack(spacing: 4) {
                        ForEach(1...5, id: \.self) { star in
                            Button {
                                rating = star
                                Haptics.selection()
                            } label: {
                                Image(systemName: star <= rating ? "star.fill" : "star")
                                    .font(.title)
                                    .foregroundColor(star <= rating ? .yellow : Color(UIColor.tertiaryLabel))
                                    .frame(minWidth: 44, minHeight: 44)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("\(star) \(star == 1 ? "estrela" : "estrelas")")
                            .accessibilityAddTraits(star == rating ? .isSelected : [])
                        }

                        Text("\(rating)/5")
                            .font(.subheadline)
                            .foregroundColor(.secondary)
                            .padding(.leading, 8)
                    }
                }

                VStack(alignment: .leading, spacing: 8) {
                    Text("Comentário")
                        .font(.headline)

                    ZStack(alignment: .topLeading) {
                        if comment.isEmpty {
                            Text("Escreve a tua opinião sobre o livro...")
                                .foregroundColor(Color(UIColor.placeholderText))
                                .padding(.horizontal, 12)
                                .padding(.vertical, 14)
                                .allowsHitTesting(false)
                        }

                        TextEditor(text: $comment)
                            .frame(minHeight: 140)
                            .padding(8)
                            .scrollContentBackground(.hidden)
                            .onChange(of: comment) { newValue in
                                if newValue.count > maxCharacters {
                                    comment = String(newValue.prefix(maxCharacters))
                                }
                            }
                    }
                    .background(Color(UIColor.secondarySystemBackground))
                    .cornerRadius(12)

                    HStack {
                        Spacer()
                        Text("\(comment.count)/\(maxCharacters)")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                }

                if let submitError {
                    Text(submitError)
                        .font(.footnote)
                        .foregroundColor(.red)
                }

                Button(action: {
                    Task { await submitReview() }
                }) {
                    HStack {
                        if isSubmitting {
                            ProgressView()
                                .tint(.white)
                        } else {
                            Text(existingReview == nil ? "Publicar" : "Guardar")
                                .font(.headline)
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .padding()
                }
                .buttonStyle(.borderedProminent)
                .tint(.bookNestButtonTint)
                .disabled(isSubmitting || comment.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            .padding()
        }
        .scrollDismissesKeyboard(.interactively)
        .navigationTitle(existingReview == nil ? "Avaliar" : "Editar avaliação")
        .navigationBarTitleDisplayMode(.inline)
    }

    @MainActor
    private func submitReview() async {
        isSubmitting = true
        submitError = nil
        let trimmed = comment.trimmingCharacters(in: .whitespacesAndNewlines)
        let success: Bool
        if let existingReview {
            success = await libraryManager.updateReview(existingReview, content: trimmed, rating: rating)
        } else {
            success = await libraryManager.addReview(
                bookId: book.id,
                bookTitle: book.title,
                content: trimmed,
                rating: rating
            )
        }
        isSubmitting = false
        if success {
            Haptics.success()
            dismiss()
        } else {
            Haptics.error()
            submitError = libraryManager.errorMessage ?? "Erro ao publicar avaliação."
        }
    }
}

// MARK: - Componente Visual de uma Crítica
struct ReviewCardView: View {
    @EnvironmentObject var libraryManager: LibraryManager
    let review: Review
    var onEdit: (() -> Void)? = nil
    var onDelete: (() -> Void)? = nil
    @State private var showDeleteConfirmation = false

    private var isCurrentUserReview: Bool {
        if let isMine = review.isMine {
            return isMine
        }
        guard let currentName = libraryManager.currentUser?.name
            .trimmingCharacters(in: .whitespacesAndNewlines),
              !currentName.isEmpty else {
            return false
        }

        return review.username.trimmingCharacters(in: .whitespacesAndNewlines)
            .caseInsensitiveCompare(currentName) == .orderedSame
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                Image(systemName: "person.circle.fill")
                    .font(.title2)
                    .foregroundColor(.secondary)
                    .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(review.username)
                            .font(.subheadline)
                            .bold()

                        if isCurrentUserReview {
                            Text("A tua avaliação")
                                .font(.caption2.weight(.semibold))
                                .foregroundColor(.bookNestAccent)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 3)
                                .background(Color.bookNestAccent.opacity(0.12))
                                .clipShape(Capsule())
                        }
                    }

                    HStack(spacing: 4) {
                        StarRatingView(rating: Double(review.rating), font: .caption2)
                        Text("• \(review.date, style: .relative)")
                            .font(.caption2)
                            .foregroundColor(.secondary)
                    }
                }
                .accessibilityElement(children: .combine)
                Spacer()

                ShareLink(item: BookShareFormatter.reviewShareText(for: review)) {
                    Image(systemName: "square.and.arrow.up")
                        .font(.subheadline)
                        .foregroundColor(.secondary)
                        .padding(4)
                }
                .accessibilityLabel("Partilhar avaliação")

                if isCurrentUserReview && (onEdit != nil || onDelete != nil) {
                    Menu {
                        if let onEdit {
                            Button {
                                onEdit()
                            } label: {
                                Label("Editar", systemImage: "pencil")
                            }
                        }
                        if onDelete != nil {
                            Button(role: .destructive) {
                                showDeleteConfirmation = true
                            } label: {
                                Label("Apagar", systemImage: "trash")
                            }
                        }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                            .font(.body)
                            .foregroundColor(.secondary)
                            .padding(4)
                    }
                    .accessibilityLabel("Opções da avaliação")
                }
            }

            Text(review.content)
                .font(.subheadline)
                .foregroundColor(.primary)
        }
        .padding()
        .background(
            isCurrentUserReview
                ? Color.bookNestAccent.opacity(0.08)
                : Color(UIColor.secondarySystemBackground)
        )
        .cornerRadius(12)
        .overlay {
            RoundedRectangle(cornerRadius: 12)
                .stroke(
                    isCurrentUserReview ? Color.bookNestAccent.opacity(0.45) : .clear,
                    lineWidth: 1.5
                )
        }
        .alert("Apagar avaliação?", isPresented: $showDeleteConfirmation) {
            Button("Cancelar", role: .cancel) {}
            Button("Apagar", role: .destructive) {
                onDelete?()
            }
        } message: {
            Text("Esta avaliação será removida permanentemente.")
        }
    }
}
