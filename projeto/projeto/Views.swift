import SwiftUI

// MARK: - Navegação Principal (Auth + TabView)
struct ContentView: View {
    @EnvironmentObject var libraryManager: LibraryManager

    var body: some View {
        Group {
            if libraryManager.isAuthenticated {
                TabView(selection: $libraryManager.selectedTab) {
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

struct BookCoverView: View {
    let url: URL?
    let width: CGFloat?
    let height: CGFloat
    var cornerRadius: CGFloat = 8
    var contentMode: ContentMode = .fill

    private var placeholderWidth: CGFloat {
        width ?? (height * 0.67)
    }

    private var isCompact: Bool {
        placeholderWidth < 75
    }

    var body: some View {
        Group {
            if let url {
                AsyncImage(url: url) { phase in
                    switch phase {
                    case .success(let image):
                        image
                            .resizable()
                            .aspectRatio(contentMode: contentMode)
                    case .failure:
                        noCoverPlaceholder
                    case .empty:
                        ZStack {
                            Color.gray.opacity(0.2)
                            ProgressView()
                        }
                        .frame(width: placeholderWidth, height: height)
                    @unknown default:
                        noCoverPlaceholder
                    }
                }
            } else {
                noCoverPlaceholder
            }
        }
        .frame(width: width, height: height)
        .cornerRadius(cornerRadius)
        .clipped()
    }

    private var noCoverPlaceholder: some View {
        ZStack {
            Color(UIColor.secondarySystemBackground)
            VStack(spacing: isCompact ? 3 : 6) {
                Image(systemName: "book.closed")
                    .font(isCompact ? .caption : .title3)
                    .foregroundColor(.secondary)
                Text("SEM CAPA DISPONÍVEL")
                    .font(.system(size: isCompact ? 7 : 10, weight: .semibold))
                    .foregroundColor(.secondary)
                    .multilineTextAlignment(.center)
                    .lineLimit(3)
                    .minimumScaleFactor(0.75)
                    .padding(.horizontal, isCompact ? 3 : 8)
            }
        }
        .frame(width: placeholderWidth, height: height)
    }
}
