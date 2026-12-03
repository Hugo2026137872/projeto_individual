import SwiftUI
import UniformTypeIdentifiers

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
    @State private var editingReview: Review? = nil

    private func bookForReview(_ review: Review) -> Book {
        libraryManager.books.first(where: { $0.id == review.bookId })
            ?? Book(
                id: review.bookId,
                title: review.bookTitle ?? "Livro",
                authors: [],
                isbn: "",
                coverURL: nil
            )
    }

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
                    ReviewCardView(
                        review: review,
                        onEdit: { editingReview = review },
                        onDelete: {
                            Task { await libraryManager.deleteReview(review) }
                        }
                    )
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
        .sheet(item: $editingReview) { review in
            NavigationStack {
                WriteReviewView(book: bookForReview(review), existingReview: review)
                    .toolbar {
                        ToolbarItem(placement: .navigationBarLeading) {
                            Button("Cancelar") { editingReview = nil }
                        }
                    }
            }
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
            let normalizedBookTitle = UserTasteProfile.normalizeTitle(book.title)
            return libraryManager.userReviews.contains { review in
                guard review.rating >= 4 else { return false }
                if review.bookId == book.id { return true }
                if let reviewTitle = review.bookTitle, !normalizedBookTitle.isEmpty {
                    return UserTasteProfile.normalizeTitle(reviewTitle) == normalizedBookTitle
                }
                return false
            }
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
                                BookCoverView(url: book.coverURL, width: 44, height: 66, cornerRadius: 6)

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
                .onChange(of: modelName) { newValue in
                    let trimmed = newValue.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !trimmed.isEmpty {
                        GeminiConfig.modelName = trimmed
                    }
                }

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

enum LibraryExporter {
    struct ExportPayload: Codable {
        let exportedAt: String
        let userName: String?
        let books: [Book]
        let reviews: [Review]
    }

    static func makeCSV(books: [Book]) -> String {
        var rows = ["id,title,authors,isbn,status,userRating,coverURL"]
        for book in books {
            let fields = [
                book.id,
                book.title,
                book.authors.joined(separator: "; "),
                book.isbn,
                book.status.rawValue,
                book.userRating.map(String.init) ?? "",
                book.coverURL?.absoluteString ?? ""
            ]
            rows.append(fields.map(escapeCSVField).joined(separator: ","))
        }
        return rows.joined(separator: "\n")
    }

    static func makeJSONData(books: [Book], reviews: [Review], userName: String?) throws -> Data {
        let formatter = ISO8601DateFormatter()
        let payload = ExportPayload(
            exportedAt: formatter.string(from: Date()),
            userName: userName,
            books: books,
            reviews: reviews
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return try encoder.encode(payload)
    }

    private static func escapeCSVField(_ value: String) -> String {
        let needsQuotes = value.contains(",") || value.contains("\"") || value.contains("\n") || value.contains("\r")
        guard needsQuotes else { return value }
        let escaped = value.replacingOccurrences(of: "\"", with: "\"\"")
        return "\"\(escaped)\""
    }
}

struct LibraryExportDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.commaSeparatedText, .json] }

    var data: Data

    init(data: Data) {
        self.data = data
    }

    init(configuration: ReadConfiguration) throws {
        self.data = configuration.file.regularFileContents ?? Data()
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}

enum LibraryImportError: LocalizedError {
    case invalidEncoding
    case unsupportedFormat
    case emptyFile

    var errorDescription: String? {
        switch self {
        case .invalidEncoding:
            return "Não foi possível ler o ficheiro selecionado."
        case .unsupportedFormat:
            return "Formato de ficheiro inválido. Usa um ficheiro JSON ou CSV exportado pelo BookNest."
        case .emptyFile:
            return "O ficheiro não contém livros para importar."
        }
    }
}

enum LibraryImporter {
    static func parse(data: Data, fileExtension: String? = nil) throws -> [Book] {
        let ext = fileExtension?.lowercased()

        if ext == "csv" {
            guard let text = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1) else {
                throw LibraryImportError.invalidEncoding
            }
            return try parseCSV(text)
        }

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601

        if let payload = try? decoder.decode(LibraryExporter.ExportPayload.self, from: data) {
            guard !payload.books.isEmpty else { throw LibraryImportError.emptyFile }
            return payload.books
        }

        if let directBooks = try? decoder.decode([Book].self, from: data) {
            guard !directBooks.isEmpty else { throw LibraryImportError.emptyFile }
            return directBooks
        }

        if ext != "json",
           let text = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1) {
            return try parseCSV(text)
        }

        throw LibraryImportError.unsupportedFormat
    }

    static func parseCSV(_ text: String) throws -> [Book] {
        let rows = parseCSVRows(text)
        guard let headerRow = rows.first, !headerRow.isEmpty else {
            throw LibraryImportError.unsupportedFormat
        }

        var columnIndex: [String: Int] = [:]
        for (idx, rawCol) in headerRow.enumerated() {
            let key = rawCol.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            if !key.isEmpty {
                columnIndex[key] = idx
            }
        }

        guard let titleIdx = columnIndex["title"] else {
            throw LibraryImportError.unsupportedFormat
        }

        var parsedBooks: [Book] = []
        for row in rows.dropFirst() {
            if row.allSatisfy({ $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }) {
                continue
            }

            func value(at key: String) -> String {
                guard let idx = columnIndex[key], idx < row.count else { return "" }
                return row[idx].trimmingCharacters(in: .whitespacesAndNewlines)
            }

            let title = row.indices.contains(titleIdx)
                ? row[titleIdx].trimmingCharacters(in: .whitespacesAndNewlines)
                : ""
            guard !title.isEmpty else { continue }

            let rawAuthors = value(at: "authors")
            let authorsList = rawAuthors
                .split(separator: ";")
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
            let authors = authorsList.isEmpty ? ["Autor Desconhecido"] : authorsList

            let isbn = value(at: "isbn")
            let rawID = value(at: "id")
            let id = !rawID.isEmpty ? rawID : (!isbn.isEmpty ? isbn : UUID().uuidString)

            let rawStatus = value(at: "status")
            let status = ReadingStatus(rawValue: rawStatus) ?? .interested

            let rawRating = value(at: "userrating")
            let userRating: Int?
            if let ratingInt = Int(rawRating), (1...5).contains(ratingInt) {
                userRating = ratingInt
            } else {
                userRating = nil
            }

            let rawCover = value(at: "coverurl")
            let coverURL = rawCover.isEmpty ? nil : URL(string: rawCover)

            parsedBooks.append(
                Book(
                    id: id,
                    title: title,
                    authors: authors,
                    isbn: isbn,
                    coverURL: coverURL,
                    status: status,
                    userRating: userRating
                )
            )
        }

        guard !parsedBooks.isEmpty else {
            throw LibraryImportError.emptyFile
        }
        return parsedBooks
    }

    private static func parseCSVRows(_ text: String) -> [[String]] {
        var rows: [[String]] = []
        var currentRow: [String] = []
        var currentField = ""
        var inQuotes = false

        let characters = Array(text)
        var i = 0
        while i < characters.count {
            let ch = characters[i]
            if inQuotes {
                if ch == "\"" {
                    if i + 1 < characters.count && characters[i + 1] == "\"" {
                        currentField.append("\"")
                        i += 1
                    } else {
                        inQuotes = false
                    }
                } else {
                    currentField.append(ch)
                }
            } else {
                if ch == "\"" {
                    inQuotes = true
                } else if ch == "," {
                    currentRow.append(currentField)
                    currentField = ""
                } else if ch == "\r" {
                    if i + 1 < characters.count && characters[i + 1] == "\n" {
                        i += 1
                    }
                    currentRow.append(currentField)
                    rows.append(currentRow)
                    currentRow = []
                    currentField = ""
                } else if ch == "\n" {
                    currentRow.append(currentField)
                    rows.append(currentRow)
                    currentRow = []
                    currentField = ""
                } else {
                    currentField.append(ch)
                }
            }
            i += 1
        }

        if !currentField.isEmpty || !currentRow.isEmpty {
            currentRow.append(currentField)
            rows.append(currentRow)
        }

        return rows
    }
}

struct DataManagementView: View {
    @EnvironmentObject var libraryManager: LibraryManager
    @State private var isSyncing = false
    @State private var feedbackMessage: String? = nil
    @State private var showClearCacheAlert = false
    @State private var exportDocument: LibraryExportDocument? = nil
    @State private var exportContentType: UTType = .json
    @State private var exportFilename = "booknest_biblioteca"
    @State private var isExporting = false
    @State private var isImportingFile = false
    @State private var isProcessingImport = false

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

            Section(header: Text("Backup da Biblioteca")) {
                Button {
                    let csv = LibraryExporter.makeCSV(books: libraryManager.books)
                    exportDocument = LibraryExportDocument(data: Data(csv.utf8))
                    exportContentType = .commaSeparatedText
                    exportFilename = "booknest_biblioteca.csv"
                    isExporting = true
                } label: {
                    Label("Exportar CSV", systemImage: "doc.text")
                }
                .disabled(libraryManager.books.isEmpty && libraryManager.reviews.isEmpty)

                Button {
                    do {
                        let jsonData = try LibraryExporter.makeJSONData(
                            books: libraryManager.books,
                            reviews: libraryManager.reviews,
                            userName: libraryManager.currentUser?.name
                        )
                        exportDocument = LibraryExportDocument(data: jsonData)
                        exportContentType = .json
                        exportFilename = "booknest_biblioteca.json"
                        isExporting = true
                    } catch {
                        feedbackMessage = "Erro ao preparar exportação: \(error.localizedDescription)"
                    }
                } label: {
                    Label("Exportar JSON", systemImage: "curlybraces")
                }
                .disabled(libraryManager.books.isEmpty && libraryManager.reviews.isEmpty)

                Button {
                    isImportingFile = true
                } label: {
                    HStack {
                        Label("Importar CSV ou JSON", systemImage: "square.and.arrow.down")
                        Spacer()
                        if isProcessingImport {
                            ProgressView()
                        }
                    }
                }
                .disabled(isProcessingImport)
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
                URLCache.shared.removeAllCachedResponses()
                feedbackMessage = "Cache local e respostas em cache limpas com sucesso."
            }
        } message: {
            Text("Remove apenas dados, imagens e respostas guardadas em cache no dispositivo; a tua conta no servidor não é afetada.")
        }
        .fileExporter(
            isPresented: $isExporting,
            document: exportDocument,
            contentType: exportContentType,
            defaultFilename: exportFilename
        ) { result in
            switch result {
            case .success:
                feedbackMessage = "Biblioteca exportada com sucesso."
            case .failure(let error):
                feedbackMessage = "Erro ao exportar: \(error.localizedDescription)"
            }
        }
        .fileImporter(
            isPresented: $isImportingFile,
            allowedContentTypes: [.json, .commaSeparatedText],
            allowsMultipleSelection: false
        ) { result in
            switch result {
            case .success(let urls):
                guard let url = urls.first else { return }
                Task {
                    isProcessingImport = true
                    defer { isProcessingImport = false }

                    let didAccess = url.startAccessingSecurityScopedResource()
                    defer {
                        if didAccess {
                            url.stopAccessingSecurityScopedResource()
                        }
                    }

                    do {
                        let data = try Data(contentsOf: url)
                        let parsedBooks = try LibraryImporter.parse(data: data, fileExtension: url.pathExtension)
                        let summary = await libraryManager.importBooks(parsedBooks)
                        if summary.failedCount > 0 {
                            feedbackMessage = "Importados \(summary.importedCount) livro(s), \(summary.skippedCount) ignorado(s) por já existirem, \(summary.failedCount) falharam."
                        } else {
                            feedbackMessage = "Importados \(summary.importedCount) livro(s) (\(summary.skippedCount) já existiam)."
                        }
                    } catch {
                        feedbackMessage = error.localizedDescription
                    }
                }
            case .failure(let error):
                feedbackMessage = "Erro ao selecionar ficheiro: \(error.localizedDescription)"
            }
        }
    }
}
