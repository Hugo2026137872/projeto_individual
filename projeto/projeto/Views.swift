import CryptoKit
import SwiftUI
import UIKit

extension Color {
    static let bookNestAccent = Color("AccentColor")
    static let bookNestButtonTint = Color(UIColor { trait in
        trait.userInterfaceStyle == .dark
            ? UIColor(red: 0.137, green: 0.525, blue: 0.267, alpha: 1.0)
            : UIColor(red: 0.118, green: 0.494, blue: 0.243, alpha: 1.0)
    })
}

enum Haptics {
    static func success() { UINotificationFeedbackGenerator().notificationOccurred(.success) }
    static func warning() { UINotificationFeedbackGenerator().notificationOccurred(.warning) }
    static func error() { UINotificationFeedbackGenerator().notificationOccurred(.error) }
    static func selection() { UISelectionFeedbackGenerator().selectionChanged() }
}

struct StarRatingView: View {
    let rating: Double
    var font: Font = .caption

    var body: some View {
        HStack(spacing: 2) {
            ForEach(1...5, id: \.self) { star in
                Image(systemName: Double(star) <= rating.rounded() ? "star.fill" : "star")
                    .foregroundColor(Double(star) <= rating.rounded() ? .yellow : Color(UIColor.tertiaryLabel))
            }
        }
        .font(font)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Avaliação")
        .accessibilityValue(String(format: "%.1f de 5 estrelas", rating))
    }
}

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
                        .toolbarBackground(.visible, for: .tabBar)

                    BarcodeImageTabView()
                        .tabItem { Label("Código", systemImage: "barcode.viewfinder") }
                        .tag(5)
                        .toolbarBackground(.visible, for: .tabBar)

                    RecomendacoesView()
                        .tabItem { Label("Sugestões", systemImage: "sparkles") }
                        .tag(2)
                        .toolbarBackground(.visible, for: .tabBar)

                    BibliotecaView()
                        .tabItem { Label("Biblioteca", systemImage: "book.closed") }
                        .tag(3)
                        .toolbarBackground(.visible, for: .tabBar)

                    PerfilView()
                        .tabItem { Label("Perfil", systemImage: "person") }
                        .tag(4)
                        .toolbarBackground(.visible, for: .tabBar)
                }
                .tint(.bookNestAccent)
            } else {
                AuthView()
            }
        }
    }
}

// MARK: - Autenticação (Login e Registo)
struct AuthView: View {
    private enum Field: Hashable {
        case name, email, password
    }

    @EnvironmentObject var libraryManager: LibraryManager
    @State private var isRegisterMode = false
    @State private var name = ""
    @State private var email = ""
    @State private var password = ""
    @State private var isSubmitting = false
    @State private var errorMessage: String? = nil
    @State private var showingServerSettings = false
    @State private var displayedServerURL = ServerConfig.baseURL
    @FocusState private var focusedField: Field?
    @ScaledMetric(relativeTo: .largeTitle) private var heroIconSize: CGFloat = 56

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 24) {
                    VStack(spacing: 8) {
                        Image(systemName: "books.vertical.fill")
                            .font(.system(size: heroIconSize))
                            .foregroundColor(.bookNestAccent)
                            .accessibilityHidden(true)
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
                                .submitLabel(.next)
                                .focused($focusedField, equals: .name)
                                .onSubmit { focusedField = .email }
                                .padding()
                                .background(Color(UIColor.secondarySystemBackground))
                                .cornerRadius(12)
                        }

                        TextField("Email", text: $email)
                            .keyboardType(.emailAddress)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .textContentType(.emailAddress)
                            .submitLabel(.next)
                            .focused($focusedField, equals: .email)
                            .onSubmit { focusedField = .password }
                            .padding()
                            .background(Color(UIColor.secondarySystemBackground))
                            .cornerRadius(12)

                        SecureField("Palavra-passe", text: $password)
                            .textContentType(isRegisterMode ? .newPassword : .password)
                            .submitLabel(.go)
                            .focused($focusedField, equals: .password)
                            .onSubmit {
                                if canSubmit && !isSubmitting {
                                    Task { await submit() }
                                }
                            }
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
                    .tint(.bookNestButtonTint)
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
            .scrollDismissesKeyboard(.interactively)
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

final class BookCoverImageCache: @unchecked Sendable {
    struct CacheMetadata: Codable {
        let etag: String?
        let lastModified: String?
    }

    static let shared = BookCoverImageCache()

    private let memoryCache = NSCache<NSString, UIImage>()
    private let cacheDirectory: URL
    private let fileManager = FileManager.default

    init(directory: URL? = nil) {
        if let directory {
            self.cacheDirectory = directory
        } else {
            let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
                ?? FileManager.default.temporaryDirectory
            self.cacheDirectory = caches.appendingPathComponent("BookCovers", isDirectory: true)
        }
        try? fileManager.createDirectory(at: self.cacheDirectory, withIntermediateDirectories: true)
    }

    private func cacheKey(for url: URL) -> String {
        let digest = SHA256.hash(data: Data(url.absoluteString.utf8))
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    private func imageFileURL(for key: String) -> URL {
        cacheDirectory.appendingPathComponent("\(key).img")
    }

    private func metadataFileURL(for key: String) -> URL {
        cacheDirectory.appendingPathComponent("\(key).meta.json")
    }

    func memoryCachedImage(for url: URL) -> UIImage? {
        let key = cacheKey(for: url)
        return memoryCache.object(forKey: key as NSString)
    }

    func cachedImage(for url: URL) -> UIImage? {
        let key = cacheKey(for: url)
        if let inMemory = memoryCache.object(forKey: key as NSString) {
            return inMemory
        }
        guard let data = try? Data(contentsOf: imageFileURL(for: key)),
              let image = UIImage(data: data) else {
            return nil
        }
        memoryCache.setObject(image, forKey: key as NSString)
        return image
    }

    func cachedMetadata(for url: URL) -> CacheMetadata? {
        let key = cacheKey(for: url)
        guard let data = try? Data(contentsOf: metadataFileURL(for: key)) else {
            return nil
        }
        return try? JSONDecoder().decode(CacheMetadata.self, from: data)
    }

    func makeConditionalRequest(for url: URL) -> URLRequest {
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
        if cachedImage(for: url) != nil, let meta = cachedMetadata(for: url) {
            if let etag = meta.etag, !etag.isEmpty {
                request.setValue(etag, forHTTPHeaderField: "If-None-Match")
            }
            if let lastModified = meta.lastModified, !lastModified.isEmpty {
                request.setValue(lastModified, forHTTPHeaderField: "If-Modified-Since")
            }
        }
        return request
    }

    func store(imageData: Data, image: UIImage, response: HTTPURLResponse, for url: URL) {
        let key = cacheKey(for: url)
        memoryCache.setObject(image, forKey: key as NSString)
        try? fileManager.createDirectory(at: cacheDirectory, withIntermediateDirectories: true)
        try? imageData.write(to: imageFileURL(for: key), options: .atomic)

        let meta = CacheMetadata(
            etag: response.value(forHTTPHeaderField: "ETag"),
            lastModified: response.value(forHTTPHeaderField: "Last-Modified")
        )
        if let metaData = try? JSONEncoder().encode(meta) {
            try? metaData.write(to: metadataFileURL(for: key), options: .atomic)
        }
    }

    func clear() {
        memoryCache.removeAllObjects()
        try? fileManager.removeItem(at: cacheDirectory)
        try? fileManager.createDirectory(at: cacheDirectory, withIntermediateDirectories: true)
    }
}

struct BookCoverView: View {
    let url: URL?
    let width: CGFloat?
    let height: CGFloat
    var cornerRadius: CGFloat = 8
    var contentMode: ContentMode = .fill

    @State private var loadedImage: UIImage? = nil
    @State private var loadedURL: URL? = nil
    @State private var loadFailed = false
    @State private var isLoading = false

    private var placeholderWidth: CGFloat {
        width ?? (height * 0.67)
    }

    private var isCompact: Bool {
        placeholderWidth < 75
    }

    private var displayedImage: UIImage? {
        if let loadedImage, loadedURL == url {
            return loadedImage
        }
        return url.flatMap { BookCoverImageCache.shared.memoryCachedImage(for: $0) }
    }

    var body: some View {
        Group {
            if let image = displayedImage {
                Image(uiImage: image)
                    .resizable()
                    .aspectRatio(contentMode: contentMode)
                    .accessibilityHidden(true)
            } else if url == nil || loadFailed {
                noCoverPlaceholder
            } else {
                ZStack {
                    Color(UIColor.secondarySystemFill)
                    ProgressView()
                }
                .frame(width: placeholderWidth, height: height)
            }
        }
        .frame(width: width, height: height)
        .cornerRadius(cornerRadius)
        .clipped()
        .task(id: url) {
            await loadCover()
        }
    }

    @MainActor
    private func loadCover() async {
        guard let url else {
            loadedImage = nil
            loadedURL = nil
            loadFailed = true
            isLoading = false
            return
        }

        if loadedURL != url {
            loadedImage = nil
            loadedURL = nil
            loadFailed = false
        }

        let memoryCached = BookCoverImageCache.shared.memoryCachedImage(for: url)
        let cached: UIImage?
        if let memoryCached {
            cached = memoryCached
        } else {
            cached = await Task.detached(priority: .userInitiated) {
                BookCoverImageCache.shared.cachedImage(for: url)
            }.value
        }

        if Task.isCancelled { return }

        if let cached {
            loadedImage = cached
            loadedURL = url
            loadFailed = false

            let meta = BookCoverImageCache.shared.cachedMetadata(for: url)
            let hasValidators = !(meta?.etag ?? "").isEmpty || !(meta?.lastModified ?? "").isEmpty
            guard hasValidators else { return }

            let request = BookCoverImageCache.shared.makeConditionalRequest(for: url)
            do {
                let (data, response) = try await URLSession.shared.data(for: request)
                if Task.isCancelled { return }
                if let http = response as? HTTPURLResponse {
                    if http.statusCode == 304 {
                        return
                    }
                    if (200..<300).contains(http.statusCode), let refreshed = UIImage(data: data) {
                        BookCoverImageCache.shared.store(imageData: data, image: refreshed, response: http, for: url)
                        loadedImage = refreshed
                        loadedURL = url
                    }
                }
            } catch {
                // Keep cached image when revalidation fails or is cancelled
            }
            return
        }

        isLoading = true
        loadFailed = false
        let request = URLRequest(url: url, cachePolicy: .useProtocolCachePolicy, timeoutInterval: 15)
        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            if Task.isCancelled {
                isLoading = false
                return
            }
            if let http = response as? HTTPURLResponse,
               (200..<300).contains(http.statusCode),
               let image = UIImage(data: data) {
                BookCoverImageCache.shared.store(imageData: data, image: image, response: http, for: url)
                loadedImage = image
                loadedURL = url
                loadFailed = false
            } else {
                loadedImage = nil
                loadedURL = nil
                loadFailed = true
            }
        } catch {
            if !Task.isCancelled && (error as? URLError)?.code != .cancelled {
                loadedImage = nil
                loadedURL = nil
                loadFailed = true
            }
        }
        isLoading = false
    }

    private var noCoverPlaceholder: some View {
        ZStack {
            Color(UIColor.secondarySystemBackground)
            VStack(spacing: 6) {
                Image(systemName: "book.closed")
                    .font(isCompact ? .body : .title3)
                    .foregroundColor(.secondary)
                if !isCompact {
                    Text("SEM CAPA DISPONÍVEL")
                        .font(.caption2.weight(.semibold))
                        .foregroundColor(.secondary)
                        .multilineTextAlignment(.center)
                        .minimumScaleFactor(0.8)
                        .padding(.horizontal, 8)
                }
            }
        }
        .frame(width: placeholderWidth, height: height)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Sem capa disponível")
    }
}
