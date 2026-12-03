import SwiftUI

// MARK: - Aba 2: Pesquisar
struct PesquisarView: View {
    @EnvironmentObject var libraryManager: LibraryManager
    @State private var textoPesquisa = ""
    @State private var filtroSelecionado = "Todos"
    @State private var resultados: [Book] = []
    @State private var isSearching = false
    @State private var searchStatusMessage = "A pesquisar..."
    @State private var searchError: String? = nil
    @State private var searchInfoNotice: String? = nil

    let filtros = ["Todos", "Ficção", "Não-ficção", "Fantasia", "História"]
    private let filtroSubjects: [String: String] = [
        "Ficção": "fiction",
        "Não-ficção": "nonfiction",
        "Fantasia": "fantasy",
        "História": "history"
    ]
    private let apiService = OpenLibraryService()

    var body: some View {
        NavigationStack(path: $libraryManager.searchPath) {
            VStack(spacing: 0) {
                VStack {
                    HStack {
                        Image(systemName: "magnifyingglass").foregroundColor(.secondary)

                        TextField("Título, autor...", text: $textoPesquisa)
                            .autocorrectionDisabled()
                            .submitLabel(.search)
                            .onSubmit {
                                Task { await realizarPesquisa() }
                            }

                        if isSearching {
                            ProgressView()
                                .padding(.horizontal, 8)
                        } else if !textoPesquisa.isEmpty {
                            Button {
                                textoPesquisa = ""
                                resultados = []
                                searchInfoNotice = nil
                            } label: {
                                Image(systemName: "xmark.circle.fill").foregroundColor(.secondary)
                            }
                            .accessibilityLabel("Limpar pesquisa")
                        }
                    }
                    .padding()
                    .background(Color(UIColor.secondarySystemBackground))
                    .cornerRadius(12)
                    .padding(.horizontal)

                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack {
                            ForEach(filtros, id: \.self) { filtro in
                                Button {
                                    filtroSelecionado = filtro
                                    Haptics.selection()
                                    if !textoPesquisa.isEmpty {
                                        Task { await realizarPesquisa() }
                                    }
                                } label: {
                                    Text(filtro)
                                        .font(.subheadline)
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
                    .padding(.vertical, 12)
                }

                List {
                    if let searchError {
                        HStack(spacing: 10) {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .foregroundColor(.orange)
                            Text(searchError)
                                .font(.caption)
                            Spacer()
                            Button("Tentar") {
                                Task { await realizarPesquisa() }
                            }
                            .font(.caption.bold())
                        }
                        .padding(10)
                        .background(Color.orange.opacity(0.12))
                        .cornerRadius(10)
                        .listRowSeparator(.hidden)
                    }

                    if let searchInfoNotice {
                        let isNotFoundNotice = resultados.isEmpty
                        HStack(spacing: 10) {
                            Image(systemName: isNotFoundNotice ? "exclamationmark.triangle.fill" : "globe")
                                .foregroundColor(isNotFoundNotice ? .orange : .bookNestAccent)
                            Text(searchInfoNotice)
                                .font(.caption)
                                .foregroundColor(.primary)
                        }
                        .padding(10)
                        .background((isNotFoundNotice ? Color.orange : Color.bookNestAccent).opacity(0.12))
                        .cornerRadius(10)
                        .listRowSeparator(.hidden)
                    }

                    Section(header: Text("Resultados").font(.headline).foregroundColor(.primary).textCase(nil)) {
                        if isSearching {
                            HStack(spacing: 10) {
                                ProgressView()
                                Text(searchStatusMessage)
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                            }
                            .listRowSeparator(.hidden)
                        } else if resultados.isEmpty {
                            if textoPesquisa.isEmpty {
                                Text("Escreva algo para pesquisar livros.")
                                    .foregroundColor(.secondary)
                            } else if OpenLibraryService.isISBNQuery(textoPesquisa) {
                                Text("Este ISBN não foi encontrado na Open Library nem na Biblioteca Nacional de Portugal. Pesquisa pelo título ou autor.")
                                    .font(.subheadline)
                                    .foregroundColor(.secondary)
                            } else {
                                Text("Nenhum livro encontrado.")
                                    .foregroundColor(.secondary)
                            }
                        } else {
                            ForEach(resultados) { livro in
                                NavigationLink(value: livro) {
                                    PesquisaRow(livro: livro)
                                }
                            }
                        }
                    }
                }
                .listStyle(.plain)
                .scrollDismissesKeyboard(.interactively)
            }
            .navigationTitle("Pesquisar")
            .navigationBarTitleDisplayMode(.large)
            .navigationDestination(for: Book.self) { livro in
                BookDetailView(book: livro)
            }
            .onAppear {
                consumePendingSearch()
            }
            .onChange(of: libraryManager.pendingSearchQuery) { _ in
                consumePendingSearch()
            }
        }
    }

    private func consumePendingSearch() {
        guard let query = libraryManager.pendingSearchQuery, !query.isEmpty else { return }
        libraryManager.pendingSearchQuery = nil
        textoPesquisa = query
        filtroSelecionado = "Todos"
        Task { await realizarPesquisa() }
    }

    @MainActor
    func realizarPesquisa() async {
        let trimmed = textoPesquisa.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        isSearching = true
        searchStatusMessage = "A pesquisar..."
        searchError = nil
        searchInfoNotice = nil

        var queryFinal = trimmed
        if let subject = filtroSubjects[filtroSelecionado] {
            queryFinal += " subject:\(subject)"
        }

        do {
            let result = try await apiService.searchBooksWithNotice(query: queryFinal) { status in
                searchStatusMessage = status
            }
            resultados = result.books
            searchInfoNotice = result.infoNotice
        } catch {
            print("Erro ao pesquisar: \(error)")
            searchError = "Erro ao pesquisar livros: \(error.localizedDescription)"
            resultados = []
        }

        isSearching = false
    }
}

struct PesquisaRow: View {
    let livro: Book

    var body: some View {
        HStack(spacing: 16) {
            BookCoverView(url: livro.coverURL, width: 60, height: 90, cornerRadius: 8)

            VStack(alignment: .leading, spacing: 4) {
                Text(livro.title)
                    .font(.headline)
                    .lineLimit(2)
                Text(livro.authors.first ?? "Autor Desconhecido")
                    .font(.subheadline)
                    .foregroundColor(.secondary)
                    .lineLimit(1)
            }
            Spacer()
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Aba 3: Recomendações
struct RecomendacoesView: View {
    @EnvironmentObject var libraryManager: LibraryManager
    @State private var recomendacoes: [RecommendedBook] = []
    @State private var isLoading = false
    @State private var errorMessage: String? = nil
    @State private var fallbackNotice: String? = nil
    @State private var engineLabel: String = GeminiConfig.hasAPIKey
        ? "Gemini (\(GeminiConfig.modelName))"
        : "Filtragem Colaborativa + Géneros"
    @State private var lastLibrarySignature: String = ""

    private let recommendationService = OnDeviceRecommendationService()

    private var librarySignature: String {
        let booksSig = libraryManager.books
            .map { "\($0.id):\($0.status.rawValue):\($0.userRating ?? 0)" }
            .sorted()
            .joined(separator: "|")
        return "\(booksSig)#reviews:\(libraryManager.reviews.count)#gemini:\(GeminiConfig.hasAPIKey):\(GeminiConfig.modelName)"
    }

    var body: some View {
        NavigationStack(path: $libraryManager.recommendationsPath) {
            List {
                if let fallbackNotice {
                    HStack(spacing: 8) {
                        Image(systemName: "info.circle.fill")
                            .foregroundColor(.orange)
                        Text(fallbackNotice)
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                    .listRowSeparator(.hidden)
                }

                Section(header: Text("Sugestões via \(engineLabel)").textCase(nil)) {
                    if isLoading {
                        HStack {
                            Spacer()
                            ProgressView(GeminiConfig.hasAPIKey
                                         ? "A gerar recomendações com Gemini..."
                                         : "A analisar os teus gostos...")
                                .padding()
                            Spacer()
                        }
                    } else if let errorMessage {
                        VStack(alignment: .leading, spacing: 10) {
                            Label("Não foi possível obter recomendações", systemImage: "exclamationmark.triangle.fill")
                                .font(.subheadline.bold())
                                .foregroundColor(.orange)
                            Text(errorMessage)
                                .font(.caption)
                                .foregroundColor(.secondary)
                            Button("Tentar novamente") {
                                Task { await carregarRecomendacoes(rotateCurrent: false) }
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(.bookNestButtonTint)
                            .controlSize(.small)
                        }
                        .padding(.vertical, 6)
                    } else if recomendacoes.isEmpty {
                        Text("Adiciona alguns livros à tua biblioteca e clica em atualizar para receberes sugestões personalizadas.")
                            .foregroundColor(.secondary)
                            .padding(.vertical, 8)
                    } else {
                        ForEach(recomendacoes) { item in
                            NavigationLink(value: item.book) {
                                HStack(alignment: .top, spacing: 12) {
                                    BookCoverView(url: item.book.coverURL, width: 55, height: 85, cornerRadius: 8)

                                    VStack(alignment: .leading, spacing: 4) {
                                        Text(item.book.title)
                                            .font(.headline)
                                            .lineLimit(2)

                                        Text(item.book.authors.joined(separator: ", "))
                                            .font(.subheadline)
                                            .foregroundColor(.secondary)

                                        HStack(alignment: .top, spacing: 6) {
                                            Image(systemName: "sparkles")
                                                .font(.caption)
                                                .foregroundColor(.bookNestAccent)
                                                .padding(.top, 1)
                                                .accessibilityHidden(true)
                                            Text(item.reason)
                                                .font(.caption)
                                                .foregroundColor(.primary)
                                        }
                                        .padding(.horizontal, 8)
                                        .padding(.vertical, 5)
                                        .background(Color.bookNestAccent.opacity(0.12))
                                        .cornerRadius(8)
                                        .padding(.top, 2)
                                    }
                                }
                                .padding(.vertical, 4)
                                .accessibilityElement(children: .combine)
                            }
                        }
                    }
                }
            }
            .navigationTitle("Recomendações")
            .navigationDestination(for: Book.self) { book in
                BookDetailView(book: book)
            }
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button(action: {
                        Task { await carregarRecomendacoes(rotateCurrent: true) }
                    }) {
                        Image(systemName: "arrow.clockwise")
                    }
                    .disabled(isLoading)
                }
            }
            .task(id: librarySignature) {
                if recomendacoes.isEmpty || lastLibrarySignature != librarySignature {
                    await carregarRecomendacoes(rotateCurrent: false)
                }
            }
        }
    }

    @MainActor
    func carregarRecomendacoes(rotateCurrent: Bool) async {
        isLoading = true
        errorMessage = nil
        let excluding = rotateCurrent ? Set(recomendacoes.map { $0.book.id }) : Set<String>()
        let excludingTitles = rotateCurrent ? recomendacoes.map { $0.book.title } : []
        do {
            let result = try await recommendationService.getRecommendations(
                for: libraryManager.books,
                userReviews: libraryManager.userReviews,
                allReviews: libraryManager.reviews,
                currentUsername: libraryManager.currentUser?.name,
                excludingIDs: excluding,
                excludingTitles: excludingTitles
            )
            recomendacoes = result.books
            engineLabel = result.engineLabel
            fallbackNotice = result.fallbackNotice
            lastLibrarySignature = librarySignature
        } catch {
            errorMessage = error.localizedDescription
        }
        isLoading = false
    }
}
