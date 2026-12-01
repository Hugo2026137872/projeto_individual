import SwiftUI

// MARK: - Navegação Principal (Auth + TabView)
struct ContentView: View {
    @EnvironmentObject var libraryManager: LibraryManager
    
    var body: some View {
        Group {
            if libraryManager.isAuthenticated {
                TabView(selection: $libraryManager.selectedTab) {
                    InicioView()
                        .tabItem { Label("Início", systemImage: "house") }
                        .tag(0)
                    
                    PesquisarView()
                        .tabItem { Label("Pesquisar", systemImage: "magnifyingglass") }
                        .tag(1)
                    
                    RecomendacoesView()
                        .tabItem { Label("Recomendações", systemImage: "sparkles") }
                        .tag(2)
                    
                    BibliotecaView()
                        .tabItem { Label("Biblioteca", systemImage: "book.closed") }
                        .tag(3)
                    
                    PerfilView()
                        .tabItem { Label("Perfil", systemImage: "person") }
                        .tag(4)
                }
                .tint(.green)
            } else {
                AuthView()
            }
        }
    }
}

// MARK: - Autenticação (Login e Registo)
struct AuthView: View {
    @EnvironmentObject var libraryManager: LibraryManager
    @State private var isRegisterMode = false
    @State private var name = ""
    @State private var email = ""
    @State private var password = ""
    @State private var isSubmitting = false
    @State private var errorMessage: String? = nil
    @State private var showingServerSettings = false
    @State private var displayedServerURL = ServerConfig.baseURL
    
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 24) {
                    VStack(spacing: 8) {
                        Image(systemName: "books.vertical.fill")
                            .font(.system(size: 56))
                            .foregroundColor(.green)
                        Text("BookNest")
                            .font(.largeTitle)
                            .bold()
                        Text(isRegisterMode ? "Cria a tua conta para começar." : "Inicia sessão na tua biblioteca.")
                            .font(.subheadline)
                            .foregroundColor(.secondary)
                    }
                    .padding(.top, 24)
                    
                    Picker("Modo", selection: $isRegisterMode) {
                        Text("Entrar").tag(false)
                        Text("Criar Conta").tag(true)
                    }
                    .pickerStyle(.segmented)
                    .onChange(of: isRegisterMode) { _ in
                        errorMessage = nil
                    }
                    
                    VStack(spacing: 14) {
                        if isRegisterMode {
                            TextField("Nome completo", text: $name)
                                .textContentType(.name)
                                .padding()
                                .background(Color(UIColor.secondarySystemBackground))
                                .cornerRadius(12)
                        }
                        
                        TextField("Email", text: $email)
                            .keyboardType(.emailAddress)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .textContentType(.emailAddress)
                            .padding()
                            .background(Color(UIColor.secondarySystemBackground))
                            .cornerRadius(12)
                        
                        SecureField("Palavra-passe", text: $password)
                            .textContentType(isRegisterMode ? .newPassword : .password)
                            .padding()
                            .background(Color(UIColor.secondarySystemBackground))
                            .cornerRadius(12)
                    }
                    
                    if let errorMessage {
                        Text(errorMessage)
                            .font(.footnote)
                            .foregroundColor(.red)
                            .multilineTextAlignment(.center)
                    }
                    
                    Button {
                        Task { await submit() }
                    } label: {
                        HStack {
                            if isSubmitting {
                                ProgressView()
                                    .tint(.white)
                            } else {
                                Text(isRegisterMode ? "Criar Conta" : "Entrar")
                                    .font(.headline)
                            }
                        }
                        .frame(maxWidth: .infinity)
                        .padding()
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.green)
                    .disabled(isSubmitting || !canSubmit)
                    
                    Button {
                        showingServerSettings = true
                    } label: {
                        Label("Configurar Servidor (\(displayedServerURL))", systemImage: "gearshape")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                    .padding(.top, 8)
                }
                .padding()
            }
            .toolbar(.hidden, for: .navigationBar)
            .sheet(isPresented: $showingServerSettings, onDismiss: {
                displayedServerURL = ServerConfig.baseURL
            }) {
                NavigationStack {
                    SettingsView()
                        .toolbar {
                            ToolbarItem(placement: .navigationBarTrailing) {
                                Button("Fechar") {
                                    showingServerSettings = false
                                }
                            }
                        }
                }
            }
        }
    }
    
    private var canSubmit: Bool {
        let trimmedEmail = email.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if isRegisterMode {
            return !trimmedName.isEmpty && !trimmedEmail.isEmpty && !password.isEmpty
        }
        return !trimmedEmail.isEmpty && !password.isEmpty
    }
    
    @MainActor
    private func submit() async {
        isSubmitting = true
        errorMessage = nil
        do {
            let trimmedEmail = email.trimmingCharacters(in: .whitespacesAndNewlines)
            if isRegisterMode {
                let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
                try await libraryManager.register(name: trimmedName, email: trimmedEmail, password: password)
            } else {
                try await libraryManager.login(email: trimmedEmail, password: password)
            }
        } catch {
            errorMessage = error.localizedDescription
        }
        isSubmitting = false
    }
}

// MARK: - Aba 1: Início
struct InicioView: View {
    @EnvironmentObject var libraryManager: LibraryManager
    
    private var featuredBooks: [Book] {
        let readingBooks = libraryManager.books.filter { $0.status == .reading }
        if !readingBooks.isEmpty {
            return Array(readingBooks.prefix(5))
        }
        return Array(libraryManager.books.prefix(5))
    }
    
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Olá, \(libraryManager.firstName)!")
                            .font(.largeTitle)
                            .bold()
                        Text("Descobre o teu próximo livro.")
                            .font(.subheadline)
                            .foregroundColor(.secondary)
                    }
                    .padding(.horizontal)
                    
                    Button(action: {
                        libraryManager.selectedTab = 1
                    }) {
                        HStack {
                            Image(systemName: "magnifyingglass").foregroundColor(.gray)
                            Text("Pesquisar livros, autores, géneros...").foregroundColor(.gray)
                            Spacer()
                        }
                        .padding()
                        .background(Color.gray.opacity(0.1))
                        .cornerRadius(12)
                        .padding(.horizontal)
                    }
                    
                    VStack(alignment: .leading) {
                        Text("Em destaque")
                            .font(.title2)
                            .bold()
                            .padding(.horizontal)
                        
                        if featuredBooks.isEmpty {
                            Button(action: { libraryManager.selectedTab = 1 }) {
                                HStack(spacing: 16) {
                                    Image(systemName: "books.vertical.fill")
                                        .font(.system(size: 36))
                                        .foregroundColor(.green)
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text("Começa a tua biblioteca")
                                            .font(.headline)
                                            .foregroundColor(.primary)
                                        Text("Pesquisa livros ou lê o código de barras ISBN para acompanhar as tuas leituras.")
                                            .font(.caption)
                                            .foregroundColor(.secondary)
                                            .multilineTextAlignment(.leading)
                                    }
                                    Spacer()
                                    Image(systemName: "chevron.right")
                                        .foregroundColor(.secondary)
                                }
                                .padding()
                                .background(Color(UIColor.secondarySystemBackground))
                                .cornerRadius(16)
                                .padding(.horizontal)
                            }
                        } else {
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 16) {
                                    ForEach(featuredBooks) { book in
                                        NavigationLink(value: book) {
                                            FeaturedBookCard(book: book)
                                        }
                                        .buttonStyle(.plain)
                                    }
                                }
                                .padding(.horizontal)
                            }
                        }
                    }
                    
                    VStack(alignment: .leading) {
                        Text("Explorar")
                            .font(.title2)
                            .bold()
                            .padding(.horizontal)
                        
                        HStack(spacing: 16) {
                            Button(action: { libraryManager.selectedTab = 1 }) {
                                ExplorarCard(icon: "magnifyingglass", title: "Descobrir")
                            }
                            Button(action: { libraryManager.selectedTab = 2 }) {
                                ExplorarCard(icon: "sparkles", title: "Recomendações")
                            }
                            Button(action: { libraryManager.selectedTab = 3 }) {
                                ExplorarCard(icon: "books.vertical", title: "Biblioteca")
                            }
                        }
                        .padding(.horizontal)
                    }
                }
                .padding(.top)
            }
            .navigationBarTitleDisplayMode(.inline)
            .navigationDestination(for: Book.self) { book in
                LibraryBookDetailView(book: book)
            }
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Text("BookNest").font(.title2).bold()
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button(action: { libraryManager.selectedTab = 4 }) {
                        Image(systemName: "person.crop.circle.fill")
                            .font(.title)
                            .foregroundColor(.gray)
                    }
                }
            }
        }
    }
}

struct FeaturedBookCard: View {
    let book: Book

    var body: some View {
        ZStack(alignment: .bottomLeading) {
            AsyncImage(url: book.coverURL) { image in
                image.resizable().scaledToFill()
            } placeholder: {
                Color(UIColor.darkGray)
            }
            .frame(width: 280, height: 170)
            .clipped()

            LinearGradient(
                colors: [.black.opacity(0.85), .black.opacity(0.2), .clear],
                startPoint: .bottom,
                endPoint: .top
            )

            VStack(alignment: .leading, spacing: 4) {
                Text(book.status.rawValue)
                    .font(.caption2.bold())
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(Color.green.opacity(0.85))
                    .foregroundColor(.white)
                    .clipShape(Capsule())

                Text(book.title)
                    .font(.title3)
                    .bold()
                    .foregroundColor(.white)
                    .lineLimit(2)

                Text(book.authors.joined(separator: ", "))
                    .font(.subheadline)
                    .foregroundColor(.white.opacity(0.85))
                    .lineLimit(1)
            }
            .padding()
        }
        .frame(width: 280, height: 170)
        .cornerRadius(16)
    }
}

struct ExplorarCard: View {
    let icon: String
    let title: String
    
    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: icon)
                .font(.title2)
            Text(title)
                .font(.caption)
                .bold()
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 16)
        .background(Color.green.opacity(0.1))
        .foregroundColor(Color(UIColor.darkGray))
        .cornerRadius(12)
    }
}

// MARK: - Aba 2: Pesquisar
struct PesquisarView: View {
    @EnvironmentObject var libraryManager: LibraryManager
    @State private var textoPesquisa = ""
    @State private var filtroSelecionado = "Todos"
    @State private var resultados: [Book] = []
    @State private var isSearching = false
    @State private var searchError: String? = nil
    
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
                        Image(systemName: "magnifyingglass").foregroundColor(.gray)
                        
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
                            } label: {
                                Image(systemName: "xmark.circle.fill").foregroundColor(.gray)
                            }
                        }
                    }
                    .padding()
                    .background(Color.gray.opacity(0.1))
                    .cornerRadius(12)
                    .padding(.horizontal)
                    
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack {
                            ForEach(filtros, id: \.self) { filtro in
                                Text(filtro)
                                    .font(.subheadline)
                                    .padding(.horizontal, 16)
                                    .padding(.vertical, 8)
                                    .background(filtroSelecionado == filtro ? Color(UIColor.darkGray) : Color.gray.opacity(0.1))
                                    .foregroundColor(filtroSelecionado == filtro ? .white : .primary)
                                    .cornerRadius(20)
                                    .onTapGesture {
                                        filtroSelecionado = filtro
                                        if !textoPesquisa.isEmpty {
                                            Task { await realizarPesquisa() }
                                        }
                                    }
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

                    Section(header: Text("Resultados").font(.headline).foregroundColor(.primary).textCase(nil)) {
                        if resultados.isEmpty && !isSearching {
                            Text(textoPesquisa.isEmpty ? "Escreva algo para pesquisar na Open Library." : "Nenhum livro encontrado.")
                                .foregroundColor(.secondary)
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
            }
            .navigationTitle("Pesquisar livros")
            .navigationBarTitleDisplayMode(.inline)
            .navigationDestination(for: Book.self) { livro in
                BookDetailView(book: livro)
            }
        }
    }
    
    @MainActor
    func realizarPesquisa() async {
        let trimmed = textoPesquisa.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        isSearching = true
        searchError = nil
        
        var queryFinal = trimmed
        if let subject = filtroSubjects[filtroSelecionado] {
            queryFinal += " subject:\(subject)"
        }
        
        do {
            resultados = try await apiService.searchBooks(query: queryFinal)
        } catch {
            print("Erro ao pesquisar: \(error)")
            searchError = "Erro ao pesquisar na Open Library: \(error.localizedDescription)"
            resultados = []
        }
        
        isSearching = false
    }
}

struct PesquisaRow: View {
    let livro: Book
    
    var body: some View {
        HStack(spacing: 16) {
            AsyncImage(url: livro.coverURL) { image in
                image.resizable().scaledToFill()
            } placeholder: {
                Rectangle().fill(Color.gray.opacity(0.3))
            }
            .frame(width: 60, height: 90)
            .cornerRadius(8)
            .clipped()
            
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
    }
}

// MARK: - Aba 3: Recomendações (IA Local)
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
                            ProgressView("A analisar os teus gostos no dispositivo...")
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
                            .tint(.green)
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
                                    AsyncImage(url: item.book.coverURL) { image in
                                        image.resizable().scaledToFill()
                                    } placeholder: {
                                        Rectangle().fill(Color.gray.opacity(0.3))
                                    }
                                    .frame(width: 55, height: 85)
                                    .cornerRadius(8)
                                    .clipped()
                                    
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text(item.book.title)
                                            .font(.headline)
                                            .lineLimit(2)
                                        
                                        Text(item.book.authors.joined(separator: ", "))
                                            .font(.subheadline)
                                            .foregroundColor(.secondary)
                                        
                                        Text("✨ \(item.reason)")
                                            .font(.caption)
                                            .foregroundColor(.green)
                                            .padding(.top, 2)
                                    }
                                }
                                .padding(.vertical, 4)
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

// MARK: - Aba 4: Biblioteca
struct BibliotecaView: View {
    @EnvironmentObject var libraryManager: LibraryManager
    @State private var filtroSelecionado = "Todos"
    @State private var mostrarScanner = false
    
    let filtros = ["Todos", "Com interesse", "A ler", "Lido", "Desisti de ler"]
    
    var livrosFiltrados: [Book] {
        if filtroSelecionado == "Todos" {
            return libraryManager.books
        } else {
            return libraryManager.books.filter { $0.status.rawValue == filtroSelecionado }
        }
    }
    
    var body: some View {
        NavigationStack(path: $libraryManager.libraryPath) {
            VStack {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack {
                        ForEach(filtros, id: \.self) { filtro in
                            Text(filtro)
                                .padding(.horizontal, 16)
                                .padding(.vertical, 8)
                                .background(filtroSelecionado == filtro ? Color.green.opacity(0.8) : Color.gray.opacity(0.1))
                                .foregroundColor(filtroSelecionado == filtro ? .white : .primary)
                                .cornerRadius(20)
                                .onTapGesture {
                                    filtroSelecionado = filtro
                                }
                        }
                    }
                    .padding(.horizontal)
                }
                
                if let errorMessage = libraryManager.errorMessage {
                    HStack(spacing: 10) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundColor(.orange)
                        Text(errorMessage)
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
                
                List {
                    if libraryManager.isLoadingData && libraryManager.books.isEmpty {
                        HStack {
                            Spacer()
                            ProgressView("A sincronizar biblioteca...")
                            Spacer()
                        }
                        .listRowSeparator(.hidden)
                    } else if livrosFiltrados.isEmpty {
                        Text(filtroSelecionado == "Todos" ? "A tua biblioteca está vazia. Adiciona livros!" : "Nenhum livro com este estado.")
                            .foregroundColor(.secondary)
                            .padding()
                            .listRowSeparator(.hidden)
                    } else {
                        ForEach(livrosFiltrados) { livro in
                            NavigationLink(value: livro) {
                                HStack(spacing: 12) {
                                    AsyncImage(url: livro.coverURL) { image in
                                        image.resizable().scaledToFill()
                                    } placeholder: {
                                        Rectangle().fill(Color.gray.opacity(0.3))
                                    }
                                    .frame(width: 50, height: 75)
                                    .cornerRadius(8)
                                    .clipped()
                                    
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
                                    
                                    Text(livro.status.rawValue)
                                        .font(.caption)
                                        .padding(.horizontal, 8)
                                        .padding(.vertical, 4)
                                        .background(Color.green.opacity(0.1))
                                        .foregroundColor(.green)
                                        .cornerRadius(8)
                                }
                            }
                        }
                    }
                }
                .listStyle(.plain)
                .refreshable {
                    await libraryManager.loadInitialData()
                }
            }
            .navigationTitle("Biblioteca")
            .navigationDestination(for: Book.self) { livro in
                LibraryBookDetailView(book: livro)
            }
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button {
                        mostrarScanner = true
                    } label: {
                        Image(systemName: "plus")
                    }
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
}

// MARK: - Vista de Gestão do Livro na Biblioteca
struct LibraryBookDetailView: View {
    @EnvironmentObject var libraryManager: LibraryManager
    @Environment(\.dismiss) var dismiss
    var book: Book
    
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
                    AsyncImage(url: currentBook.coverURL) { image in
                        image.resizable().scaledToFill()
                    } placeholder: {
                        Rectangle().fill(Color.gray.opacity(0.3))
                    }
                    .frame(width: 80, height: 120)
                    .cornerRadius(8)
                    .clipped()
                    
                    VStack(alignment: .leading, spacing: 6) {
                        Text(currentBook.title)
                            .font(.title3)
                            .bold()
                        Text(currentBook.authors.joined(separator: ", "))
                            .font(.subheadline)
                            .foregroundColor(.secondary)
                        
                        HStack(spacing: 2) {
                            if let averageRating {
                                let filledStars = Int(averageRating.rounded())
                                ForEach(1...5, id: \.self) { star in
                                    Image(systemName: "star.fill")
                                        .foregroundColor(star <= filledStars ? .yellow : .gray.opacity(0.4))
                                        .font(.caption)
                                }
                                Text(String(format: "%.1f (%d)", averageRating, bookReviews.count))
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                                    .padding(.leading, 4)
                            } else {
                                ForEach(1...5, id: \.self) { _ in
                                    Image(systemName: "star")
                                        .foregroundColor(.gray.opacity(0.4))
                                        .font(.caption)
                                }
                                Text("Sem avaliações")
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                                    .padding(.leading, 4)
                            }
                        }
                    }
                }
                
                VStack(alignment: .leading, spacing: 12) {
                    Text("Estado de leitura")
                        .font(.headline)
                    
                    VStack(spacing: 0) {
                        ForEach(ReadingStatus.allCases, id: \.self) { status in
                            Button(action: {
                                libraryManager.updateStatus(for: currentBook.id, status: status)
                            }) {
                                HStack(spacing: 12) {
                                    Image(systemName: currentBook.status == status ? "largecircle.fill.circle" : "circle")
                                        .foregroundColor(currentBook.status == status ? .green : .gray)
                                    
                                    Image(systemName: iconForStatus(status))
                                        .foregroundColor(.primary)
                                        .frame(width: 20)
                                    
                                    Text(status.rawValue)
                                        .foregroundColor(.primary)
                                    
                                    Spacer()
                                }
                                .padding()
                                .background(currentBook.status == status ? Color.green.opacity(0.08) : Color.clear)
                            }
                            if status != ReadingStatus.allCases.last {
                                Divider()
                            }
                        }
                    }
                    .background(Color(UIColor.secondarySystemBackground))
                    .cornerRadius(12)
                }
                
                VStack(spacing: 0) {
                    NavigationLink(destination: WriteReviewView(book: currentBook)) {
                        HStack {
                            Image(systemName: "star")
                            Text("Avaliar e comentar")
                            Spacer()
                            Image(systemName: "chevron.right").foregroundColor(.gray)
                        }
                        .padding()
                        .foregroundColor(.primary)
                    }
                    
                    Divider()
                    
                    Button(action: {
                        libraryManager.removeBook(bookId: currentBook.id)
                        dismiss()
                    }) {
                        HStack {
                            Image(systemName: "trash")
                            Text("Remover da biblioteca")
                            Spacer()
                        }
                        .padding()
                        .foregroundColor(.red)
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
                            ReviewCardView(review: review)
                        }
                    }
                }
            }
            .padding()
        }
        .navigationBarTitleDisplayMode(.inline)
        .task(id: book.id) {
            await libraryManager.refreshBookDetails(book: currentBook)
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
}

// MARK: - Aba 5: Perfil
private enum ProfileDestination: Hashable {
    case reviews
    case likes
    case settings
    case aiModel
    case dataManagement
}

struct PerfilView: View {
    @EnvironmentObject var libraryManager: LibraryManager

    var body: some View {
        NavigationStack(path: $libraryManager.profilePath) {
            VStack(spacing: 0) {
                List {
                    HStack(spacing: 16) {
                        Image(systemName: "person.circle.fill")
                            .resizable()
                            .frame(width: 60, height: 60)
                            .foregroundColor(.gray.opacity(0.5))

                        VStack(alignment: .leading, spacing: 4) {
                            Text(libraryManager.currentUser?.name ?? "Utilizador")
                                .font(.title2)
                                .bold()
                            Text(libraryManager.currentUser?.email ?? "")
                                .font(.subheadline)
                                .foregroundColor(.secondary)
                        }
                    }
                    .padding(.vertical, 8)
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)

                    Section {
                        Button(action: { libraryManager.selectedTab = 3 }) {
                            Label("A minha biblioteca", systemImage: "book")
                                .foregroundColor(.primary)
                        }
                        NavigationLink(value: ProfileDestination.reviews) {
                            Label("As minhas avaliações", systemImage: "star")
                        }
                        NavigationLink(value: ProfileDestination.likes) {
                            Label("Os meus gostos", systemImage: "heart")
                        }
                        NavigationLink(value: ProfileDestination.settings) {
                            Label("Definições", systemImage: "gearshape")
                        }
                    }

                    Section(header: Text("Modelo de IA")) {
                        NavigationLink(value: ProfileDestination.aiModel) {
                            Label("IA de Recomendações (Gemini)", systemImage: "cpu")
                        }
                    }

                    Section(header: Text("Privacidade")) {
                        NavigationLink(value: ProfileDestination.dataManagement) {
                            Label("Gestão de dados", systemImage: "lock.shield")
                        }
                    }

                    Section {
                        Button(role: .destructive) {
                            Task { await libraryManager.logout() }
                        } label: {
                            Label("Terminar sessão", systemImage: "rectangle.portrait.and.arrow.right")
                        }
                    }
                }
                .listStyle(.insetGrouped)
                .navigationTitle("Perfil")
                .navigationBarTitleDisplayMode(.large)
            }
            .navigationDestination(for: ProfileDestination.self) { destination in
                switch destination {
                case .reviews:
                    MyReviewsListView()
                case .likes:
                    MyLikesView()
                case .settings:
                    SettingsView()
                case .aiModel:
                    AIModelSettingsView()
                case .dataManagement:
                    DataManagementView()
                }
            }
        }
    }
}

struct MyReviewsListView: View {
    @EnvironmentObject var libraryManager: LibraryManager
    @Environment(\.dismiss) private var dismiss
    
    var body: some View {
        List {
            if libraryManager.isLoadingData && libraryManager.userReviews.isEmpty {
                HStack {
                    Spacer()
                    ProgressView("A carregar avaliações...")
                    Spacer()
                }
                .listRowSeparator(.hidden)
            } else if libraryManager.userReviews.isEmpty {
                Text("Ainda não escreveste nenhuma avaliação.")
                    .foregroundColor(.secondary)
            } else {
                ForEach(libraryManager.userReviews) { review in
                    ReviewCardView(review: review)
                        .listRowSeparator(.hidden)
                }
            }
        }
        .listStyle(.plain)
        .navigationTitle("As minhas avaliações")
        .navigationBarBackButtonHidden(true)
        .toolbar {
            ToolbarItem(placement: .navigationBarLeading) {
                Button {
                    dismiss()
                } label: {
                    Label("Perfil", systemImage: "chevron.left")
                }
            }
        }
        .task {
            await libraryManager.refreshUserReviews()
        }
        .refreshable {
            await libraryManager.refreshUserReviews()
        }
    }
}

struct SettingsView: View {
    @EnvironmentObject var libraryManager: LibraryManager
    @State private var serverURL: String = ServerConfig.baseURL
    @State private var connectionStatus: String? = nil
    @State private var isTesting = false
    
    var body: some View {
        Form {
            Section(header: Text("Servidor Web (API)")) {
                TextField("URL da API", text: $serverURL)
                    .keyboardType(.URL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                
                Button("Usar IP Host (192.168.221.1:3000)") {
                    serverURL = "http://192.168.221.1:3000/api"
                }
                
                Button("Usar Localhost (localhost:3000)") {
                    serverURL = "http://localhost:3000/api"
                }
            }
            
            Section {
                Button {
                    Task { await saveAndTest() }
                } label: {
                    HStack {
                        Text("Guardar e Sincronizar")
                        Spacer()
                        if isTesting {
                            ProgressView()
                        }
                    }
                }
                .disabled(isTesting || serverURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                
                if let connectionStatus {
                    Text(connectionStatus)
                        .font(.footnote)
                        .foregroundColor(connectionStatus.contains("Ligado") ? .green : .red)
                }
            }
        }
        .navigationTitle("Definições")
    }
    
    @MainActor
    private func saveAndTest() async {
        isTesting = true
        ServerConfig.baseURL = serverURL
        serverURL = ServerConfig.baseURL
        
        let healthy = await RemoteBookRepository().checkHealth()
        if healthy {
            if libraryManager.isAuthenticated {
                await libraryManager.loadInitialData()
                connectionStatus = "Ligado ao servidor e biblioteca sincronizada."
            } else {
                connectionStatus = "Ligado ao servidor com sucesso."
            }
        } else {
            connectionStatus = "Não foi possível ligar a \(ServerConfig.baseURL)."
        }
        isTesting = false
    }
}

struct MyLikesView: View {
    @EnvironmentObject var libraryManager: LibraryManager

    private var favoriteBooks: [Book] {
        libraryManager.books.filter { book in
            if let rating = book.userRating, rating >= 4 {
                return true
            }
            return libraryManager.reviewsFor(book: book).contains { $0.rating >= 4 }
        }
    }

    private var readCount: Int {
        libraryManager.books.filter { $0.status == .read }.count
    }

    private var readingCount: Int {
        libraryManager.books.filter { $0.status == .reading }.count
    }

    var body: some View {
        List {
            Section(header: Text("Resumo de Leitura")) {
                HStack {
                    Label("Total na biblioteca", systemImage: "books.vertical")
                    Spacer()
                    Text("\(libraryManager.books.count)").foregroundColor(.secondary)
                }
                HStack {
                    Label("Livros lidos", systemImage: "checkmark.circle")
                    Spacer()
                    Text("\(readCount)").foregroundColor(.secondary)
                }
                HStack {
                    Label("A ler atualmente", systemImage: "book")
                    Spacer()
                    Text("\(readingCount)").foregroundColor(.secondary)
                }
                HStack {
                    Label("Avaliações escritas", systemImage: "star")
                    Spacer()
                    Text("\(libraryManager.userReviews.count)").foregroundColor(.secondary)
                }
            }

            Section(header: Text("Livros com melhor avaliação (4★ ou mais)")) {
                if favoriteBooks.isEmpty {
                    Text("Avalia livros com 4 ou 5 estrelas para aparecerem nos teus favoritos.")
                        .font(.subheadline)
                        .foregroundColor(.secondary)
                } else {
                    ForEach(favoriteBooks) { book in
                        NavigationLink(destination: LibraryBookDetailView(book: book)) {
                            HStack(spacing: 12) {
                                AsyncImage(url: book.coverURL) { image in
                                    image.resizable().scaledToFill()
                                } placeholder: {
                                    Rectangle().fill(Color.gray.opacity(0.3))
                                }
                                .frame(width: 44, height: 66)
                                .cornerRadius(6)
                                .clipped()

                                VStack(alignment: .leading, spacing: 4) {
                                    Text(book.title)
                                        .font(.headline)
                                        .lineLimit(2)
                                    Text(book.authors.joined(separator: ", "))
                                        .font(.caption)
                                        .foregroundColor(.secondary)
                                        .lineLimit(1)
                                }
                            }
                        }
                    }
                }
            }
        }
        .navigationTitle("Os meus gostos")
        .navigationBarTitleDisplayMode(.inline)
    }
}

struct AIModelSettingsView: View {
    @EnvironmentObject var libraryManager: LibraryManager
    @State private var apiKey: String = GeminiConfig.apiKey
    @State private var modelName: String = GeminiConfig.modelName
    @State private var availableModels: [String] = []
    @State private var isLoadingModels = false
    @State private var statusMessage: String? = nil
    @State private var isConnected = false
    @State private var isTesting = false
    @State private var maxResults: Int = RecommendationConfig.maxResults
    @State private var prioritizeAuthors: Bool = RecommendationConfig.prioritizeAuthors

    private var profile: UserTasteProfile {
        UserTasteProfile.build(from: libraryManager.books, reviews: libraryManager.userReviews)
    }

    private var collaborativeMatchesCount: Int {
        OnDeviceRecommendationService.findCollaborativeCandidates(
            profile: profile,
            allReviews: libraryManager.reviews,
            currentUsername: libraryManager.currentUser?.name
        ).count
    }

    var body: some View {
        Form {
            geminiKeySection
            geminiModelSection
            preferencesSection
            tasteProfileSection
        }
        .navigationTitle("IA de Recomendações")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var geminiKeySection: some View {
        Section(header: Text("Google Gemini (API Gratuita)")) {
            SecureField("Chave API do Gemini", text: $apiKey)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()

            Text("Obtém uma chave gratuita em aistudio.google.com. A chave é guardada no Keychain do dispositivo.")
                .font(.caption2)
                .foregroundColor(.secondary)

            Button {
                Task { await saveAndTestGemini() }
            } label: {
                HStack {
                    Text("Guardar e Testar Gemini")
                    Spacer()
                    if isTesting {
                        ProgressView()
                    }
                }
            }
            .disabled(isTesting)

            if !apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                Button("Remover chave (usar apenas local)", role: .destructive) {
                    apiKey = ""
                    GeminiConfig.apiKey = ""
                    availableModels = []
                    statusMessage = "Chave removida. A usar filtragem colaborativa e géneros locais."
                    isConnected = false
                }
            }

            if let statusMessage {
                Text(statusMessage)
                    .font(.footnote)
                    .foregroundColor(isConnected ? .green : .red)
            }
        }
    }

    private var geminiModelSection: some View {
        Section(header: Text("Modelo Gemini")) {
            TextField("Modelo Gemini", text: $modelName)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()

            Button("gemini-3.8-flash (Recomendado)") {
                modelName = "gemini-3.8-flash"
            }

            Button("gemini-3.6-flash (Estável)") {
                modelName = "gemini-3.6-flash"
            }

            Button("gemini-3.5-flash-lite (Mais rápido)") {
                modelName = "gemini-3.5-flash-lite"
            }

            Button {
                Task { await loadAvailableModels() }
            } label: {
                HStack {
                    Text("Carregar modelos disponíveis da API")
                    Spacer()
                    if isLoadingModels {
                        ProgressView()
                    }
                }
            }
            .disabled(isLoadingModels || apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

            if !availableModels.isEmpty {
                Picker("Escolher modelo da conta", selection: $modelName) {
                    ForEach(availableModels, id: \.self) { model in
                        Text(model).tag(model)
                    }
                }
            }
        }
    }

    private var preferencesSection: some View {
        Section(header: Text("Preferências")) {
            Stepper("Número de sugestões: \(maxResults)", value: $maxResults, in: 3...10)
                .onChange(of: maxResults) { value in
                    RecommendationConfig.maxResults = value
                }

            Toggle("Priorizar autores favoritos", isOn: $prioritizeAuthors)
                .onChange(of: prioritizeAuthors) { value in
                    RecommendationConfig.prioritizeAuthors = value
                }
        }
    }

    private var tasteProfileSection: some View {
        Section(header: Text("Perfil detetado nos teus gostos")) {
            HStack {
                Text("Livros nos gostos")
                Spacer()
                Text("\(profile.likedBooks.count)")
                    .foregroundColor(.secondary)
            }

            HStack {
                Text("Sugestões de leitores semelhantes")
                Spacer()
                Text("\(collaborativeMatchesCount)")
                    .foregroundColor(.secondary)
            }

            VStack(alignment: .leading, spacing: 4) {
                Text("Autores favoritos")
                    .font(.subheadline)
                Text(profile.favoriteAuthors.isEmpty
                     ? "Ainda sem autores favoritos."
                     : profile.favoriteAuthors.prefix(5).joined(separator: ", "))
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
        }
    }

    @MainActor
    private func saveAndTestGemini() async {
        isTesting = true
        GeminiConfig.apiKey = apiKey
        GeminiConfig.modelName = modelName
        apiKey = GeminiConfig.apiKey
        modelName = GeminiConfig.modelName

        let (ok, message) = await OnDeviceRecommendationService().testGeminiConnection(
            apiKey: apiKey,
            model: modelName
        )
        isConnected = ok
        statusMessage = message
        isTesting = false
    }

    @MainActor
    private func loadAvailableModels() async {
        isLoadingModels = true
        do {
            let models = try await OnDeviceRecommendationService().fetchAvailableGeminiModels(apiKey: apiKey)
            availableModels = models
            if let first = models.first, !models.contains(modelName) {
                modelName = first
            }
            isConnected = true
            statusMessage = "\(models.count) modelos disponíveis carregados."
        } catch {
            isConnected = false
            statusMessage = error.localizedDescription
        }
        isLoadingModels = false
    }
}

struct DataManagementView: View {
    @EnvironmentObject var libraryManager: LibraryManager
    @State private var isSyncing = false
    @State private var feedbackMessage: String? = nil
    @State private var showClearCacheAlert = false

    var body: some View {
        Form {
            Section(header: Text("Estado da Sincronização")) {
                HStack {
                    Text("Servidor API")
                    Spacer()
                    Text(ServerConfig.baseURL)
                        .font(.caption)
                        .foregroundColor(.secondary)
                        .lineLimit(1)
                }
                HStack {
                    Text("Livros sincronizados")
                    Spacer()
                    Text("\(libraryManager.books.count)")
                        .foregroundColor(.secondary)
                }
                HStack {
                    Text("Avaliações sincronizadas")
                    Spacer()
                    Text("\(libraryManager.reviews.count)")
                        .foregroundColor(.secondary)
                }
            }

            Section {
                Button {
                    Task {
                        isSyncing = true
                        await libraryManager.loadInitialData()
                        isSyncing = false
                        feedbackMessage = libraryManager.errorMessage ?? "Dados sincronizados com sucesso."
                    }
                } label: {
                    HStack {
                        Label("Sincronizar agora", systemImage: "arrow.triangle.2.circlepath")
                        Spacer()
                        if isSyncing {
                            ProgressView()
                        }
                    }
                }
                .disabled(isSyncing)

                Button(role: .destructive) {
                    showClearCacheAlert = true
                } label: {
                    Label("Limpar cache local", systemImage: "trash")
                }
            }

            if let feedbackMessage {
                Section {
                    Text(feedbackMessage)
                        .font(.footnote)
                        .foregroundColor(.secondary)
                }
            }
        }
        .navigationTitle("Gestão de dados")
        .navigationBarTitleDisplayMode(.inline)
        .alert("Limpar cache local?", isPresented: $showClearCacheAlert) {
            Button("Cancelar", role: .cancel) {}
            Button("Limpar", role: .destructive) {
                UserDefaults.standard.removeObject(forKey: "booknest_saved_books_v1")
                UserDefaults.standard.removeObject(forKey: "booknest_saved_reviews_v1")
                feedbackMessage = "Cache local limpa com sucesso."
            }
        } message: {
            Text("Remove apenas dados guardados localmente em cache; a tua conta no servidor não é afetada.")
        }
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
    @State private var foundBook: Book?
    @State private var searchError: String? = nil
    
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
                        .font(.system(size: 80))
                        .foregroundColor(.blue)
                        .padding(.bottom, 10)
                    
                    VStack(spacing: 12) {
                        Text("Insira o ISBN manualmente:")
                            .font(.headline)
                        
                        TextField("Ex: 9780132350884", text: $manualISBN)
                            .textFieldStyle(.roundedBorder)
                            .keyboardType(.numbersAndPunctuation)
                            .autocorrectionDisabled()
                            .padding(.horizontal)
                        
                        Button("Pesquisar") {
                            let cleanISBN = OpenLibraryService.normalizeISBN(manualISBN)
                            if !cleanISBN.isEmpty {
                                Task { await fetchBookData(isbn: cleanISBN) }
                            }
                        }
                        .buttonStyle(.borderedProminent)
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
                    ProgressView("A pesquisar na Open Library...")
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
        searchError = nil
        do {
            let book = try await openLibraryService.fetchBookBy(isbn: isbn)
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

struct BookDetailView: View {
    @EnvironmentObject var libraryManager: LibraryManager
    var book: Book
    var onCloseParent: (() -> Void)? = nil
    
    @State private var mostrarSucesso = false
    @State private var isLoadingReviews = false
    @Environment(\.dismiss) var dismiss
    
    var livroJaAdicionado: Bool {
        libraryManager.books.contains(where: { $0.id == book.id })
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
                AsyncImage(url: book.coverURL) { image in
                    image.resizable().scaledToFit()
                } placeholder: {
                    Rectangle().fill(Color.gray.opacity(0.3))
                }
                .frame(height: 250)
                .cornerRadius(12)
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
                        let filledStars = Int(averageRating.rounded())
                        ForEach(1...5, id: \.self) { star in
                            Image(systemName: "star.fill")
                                .foregroundColor(star <= filledStars ? .yellow : .gray.opacity(0.4))
                        }
                        Text(String(format: "%.1f (%d)", averageRating, bookReviews.count))
                            .foregroundColor(.secondary)
                            .font(.subheadline)
                    } else {
                        ForEach(1...5, id: \.self) { _ in
                            Image(systemName: "star")
                                .foregroundColor(.gray.opacity(0.5))
                        }
                        Text("Sem avaliações")
                            .foregroundColor(.secondary)
                            .font(.subheadline)
                    }
                }
                
                VStack(alignment: .leading, spacing: 8) {
                    Text("Detalhes do livro")
                        .font(.headline)
                    if !book.isbn.isEmpty {
                        Text("ISBN: \(book.isbn)")
                            .font(.subheadline)
                            .foregroundColor(.secondary)
                    }
                    Text("Dados obtidos através da Open Library. Adiciona este livro à tua biblioteca para acompanhar o progresso de leitura.")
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
                                .foregroundColor(.green)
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
                            ReviewCardView(review: review)
                        }
                    }
                }
                .padding(.top, 8)
                
                Spacer(minLength: 30)
                
                if livroJaAdicionado {
                    Button(action: {}) {
                        Label("Já está na tua biblioteca", systemImage: "checkmark")
                            .font(.headline)
                            .frame(maxWidth: .infinity)
                            .padding()
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.gray)
                    .disabled(true)
                } else {
                    Button(action: {
                        libraryManager.addBook(book)
                        mostrarSucesso = true
                    }) {
                        Text("Adicionar à biblioteca")
                            .font(.headline)
                            .frame(maxWidth: .infinity)
                            .padding()
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(Color(UIColor.darkGray))
                }
            }
            .padding()
        }
        .navigationTitle("Detalhes")
        .navigationBarTitleDisplayMode(.inline)
        .task(id: book.id) {
            await loadBookReviews()
        }
        .fullScreenCover(isPresented: $mostrarSucesso) {
            EcraSucessoView(tituloLivro: book.title, onGoToLibrary: onCloseParent)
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
    
    var body: some View {
        VStack(spacing: 24) {
            Spacer()
            
            ZStack {
                Circle()
                    .fill(Color.green.opacity(0.1))
                    .frame(width: 120, height: 120)
                Image(systemName: "book.closed.fill")
                    .font(.system(size: 50))
                    .foregroundColor(Color(UIColor.darkGray))
                
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 30))
                    .foregroundColor(.green)
                    .offset(x: 30, y: 30)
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
                .tint(Color(UIColor.darkGray))
                
                Button(action: {
                    dismiss()
                }) {
                    Text("Continuar a explorar")
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .padding()
                }
                .buttonStyle(.bordered)
                .foregroundColor(Color(UIColor.darkGray))
            }
            .padding(.horizontal)
            .padding(.bottom, 20)
        }
    }
}

// MARK: - Vista de Escrever Avaliação e Crítica
struct WriteReviewView: View {
    @EnvironmentObject var libraryManager: LibraryManager
    @Environment(\.dismiss) var dismiss
    var book: Book
    
    @State private var rating: Int = 4
    @State private var comment: String = ""
    @State private var isSubmitting = false
    @State private var submitError: String? = nil
    private let maxCharacters = 500
    
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                HStack(spacing: 16) {
                    AsyncImage(url: book.coverURL) { image in
                        image.resizable().scaledToFill()
                    } placeholder: {
                        Rectangle().fill(Color.gray.opacity(0.3))
                    }
                    .frame(width: 70, height: 105)
                    .cornerRadius(8)
                    .clipped()
                    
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
                    
                    HStack(spacing: 12) {
                        ForEach(1...5, id: \.self) { star in
                            Image(systemName: star <= rating ? "star.fill" : "star")
                                .font(.title)
                                .foregroundColor(star <= rating ? .yellow : .gray.opacity(0.4))
                                .onTapGesture {
                                    rating = star
                                }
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
                                .foregroundColor(.gray.opacity(0.6))
                                .padding(.horizontal, 12)
                                .padding(.vertical, 14)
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
                            Text("Publicar")
                                .font(.headline)
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .padding()
                }
                .buttonStyle(.borderedProminent)
                .tint(Color(UIColor.darkGray))
                .disabled(isSubmitting || comment.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            .padding()
        }
        .navigationTitle("Avaliar")
        .navigationBarTitleDisplayMode(.inline)
    }

    @MainActor
    private func submitReview() async {
        isSubmitting = true
        submitError = nil
        let trimmed = comment.trimmingCharacters(in: .whitespacesAndNewlines)
        let success = await libraryManager.addReview(
            bookId: book.id,
            bookTitle: book.title,
            content: trimmed,
            rating: rating
        )
        isSubmitting = false
        if success {
            dismiss()
        } else {
            submitError = libraryManager.errorMessage ?? "Erro ao publicar avaliação."
        }
    }
}

// MARK: - Componente Visual de uma Crítica
struct ReviewCardView: View {
    @EnvironmentObject var libraryManager: LibraryManager
    let review: Review

    private var isCurrentUserReview: Bool {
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
                    .foregroundColor(.gray)
                
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(review.username)
                            .font(.subheadline)
                            .bold()

                        if isCurrentUserReview {
                            Text("A tua avaliação")
                                .font(.caption2.weight(.semibold))
                                .foregroundColor(.green)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 3)
                                .background(Color.green.opacity(0.12))
                                .clipShape(Capsule())
                        }
                    }
                    
                    HStack(spacing: 2) {
                        ForEach(1...5, id: \.self) { star in
                            Image(systemName: "star.fill")
                                .font(.caption2)
                                .foregroundColor(star <= review.rating ? .yellow : .gray.opacity(0.3))
                        }
                        Text("• \(review.date, style: .relative)")
                            .font(.caption2)
                            .foregroundColor(.secondary)
                            .padding(.leading, 4)
                    }
                }
                Spacer()
            }
            
            Text(review.content)
                .font(.subheadline)
                .foregroundColor(.primary)
        }
        .padding()
        .background(
            isCurrentUserReview
                ? Color.green.opacity(0.08)
                : Color(UIColor.secondarySystemBackground)
        )
        .cornerRadius(12)
        .overlay {
            RoundedRectangle(cornerRadius: 12)
                .stroke(
                    isCurrentUserReview ? Color.green.opacity(0.45) : .clear,
                    lineWidth: 1.5
                )
        }
    }
}
