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

                    BarcodeImageTabView()
                        .tabItem { Label("Código", systemImage: "barcode.viewfinder") }
                        .tag(5)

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
        NavigationStack(path: $libraryManager.homePath) {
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
