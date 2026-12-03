import Charts
import SwiftUI
import UniformTypeIdentifiers

// MARK: - Aba 5: Perfil
private enum ProfileDestination: Hashable {
    case stats
    case reviews
    case likes
    case settings
    case aiModel
    case dataManagement
}

struct ReadingStats {
    struct StatusCount: Identifiable, Equatable {
        let status: ReadingStatus
        let count: Int
        var id: String { status.rawValue }
    }

    struct RatingBucket: Identifiable, Equatable {
        let stars: Int
        let count: Int
        var id: Int { stars }
    }

    let totalBooks: Int
    let readCount: Int
    let readingCount: Int
    let interestedCount: Int
    let droppedCount: Int
    let averageRating: Double?
    let statusBreakdown: [StatusCount]
    let ratingDistribution: [RatingBucket]

    static func compute(books: [Book], userReviews: [Review]) -> ReadingStats {
        var countsByStatus: [ReadingStatus: Int] = [:]
        for book in books {
            countsByStatus[book.status, default: 0] += 1
        }

        let breakdown = ReadingStatus.allCases.map { status in
            StatusCount(status: status, count: countsByStatus[status, default: 0])
        }

        let bookRatings = books.compactMap(\.userRating).filter { (1...5).contains($0) }
        let ratings = bookRatings.isEmpty
            ? userReviews.map(\.rating).filter { (1...5).contains($0) }
            : bookRatings

        let average: Double? = ratings.isEmpty
            ? nil
            : Double(ratings.reduce(0, +)) / Double(ratings.count)

        var ratingCounts: [Int: Int] = [:]
        for rating in ratings {
            ratingCounts[rating, default: 0] += 1
        }
        let distribution = (1...5).map { stars in
            RatingBucket(stars: stars, count: ratingCounts[stars, default: 0])
        }

        return ReadingStats(
            totalBooks: books.count,
            readCount: countsByStatus[.read, default: 0],
            readingCount: countsByStatus[.reading, default: 0],
            interestedCount: countsByStatus[.interested, default: 0],
            droppedCount: countsByStatus[.dropped, default: 0],
            averageRating: average,
            statusBreakdown: breakdown,
            ratingDistribution: distribution
        )
    }

    func goalProgress(target: Int) -> Double {
        let safeTarget = max(1, target)
        return min(1.0, Double(readCount) / Double(safeTarget))
    }
}

struct PerfilView: View {
    @EnvironmentObject var libraryManager: LibraryManager
    @AppStorage("booknest_annual_reading_goal") private var annualGoal: Int = 12
    @State private var showLogoutConfirmation = false

    private var stats: ReadingStats {
        ReadingStats.compute(books: libraryManager.books, userReviews: libraryManager.userReviews)
    }

    var body: some View {
        NavigationStack(path: $libraryManager.profilePath) {
            VStack(spacing: 0) {
                List {
                    HStack(spacing: 16) {
                        Image(systemName: "person.circle.fill")
                            .resizable()
                            .frame(width: 60, height: 60)
                            .foregroundColor(Color(UIColor.tertiaryLabel))
                            .accessibilityHidden(true)

                        VStack(alignment: .leading, spacing: 4) {
                            Text(libraryManager.currentUser?.name ?? "Utilizador")
                                .font(.title2)
                                .bold()
                            Text(libraryManager.currentUser?.email ?? "")
                                .font(.subheadline)
                                .foregroundColor(.secondary)
                        }
                        .accessibilityElement(children: .combine)
                    }
                    .padding(.vertical, 8)
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)

                    Section(header: Text("Objetivo e Estatísticas")) {
                        HStack(spacing: 14) {
                            ZStack {
                                Circle()
                                    .stroke(Color(UIColor.systemFill), lineWidth: 5)
                                Circle()
                                    .trim(from: 0, to: stats.goalProgress(target: annualGoal))
                                    .stroke(Color.bookNestAccent, style: StrokeStyle(lineWidth: 5, lineCap: .round))
                                    .rotationEffect(.degrees(-90))
                                Text("\(Int((stats.goalProgress(target: annualGoal) * 100).rounded()))%")
                                    .font(.caption2.bold())
                            }
                            .frame(width: 44, height: 44)

                            VStack(alignment: .leading, spacing: 2) {
                                Text("Meta de leitura")
                                    .font(.headline)
                                Text("\(stats.readCount) de \(annualGoal) livros lidos")
                                    .font(.subheadline)
                                    .foregroundColor(.secondary)
                            }
                            Spacer()
                        }
                        .padding(.vertical, 4)
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel("Meta de leitura")
                        .accessibilityValue("\(stats.readCount) de \(annualGoal) livros lidos, \(Int((stats.goalProgress(target: annualGoal) * 100).rounded()))%")

                        NavigationLink(value: ProfileDestination.stats) {
                            Label("Estatísticas e gráficos", systemImage: "chart.bar.xaxis")
                        }
                    }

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
                            showLogoutConfirmation = true
                        } label: {
                            Label("Terminar sessão", systemImage: "rectangle.portrait.and.arrow.right")
                        }
                    }
                }
                .listStyle(.insetGrouped)
                .navigationTitle("Perfil")
                .navigationBarTitleDisplayMode(.large)
                .confirmationDialog(
                    "Terminar sessão?",
                    isPresented: $showLogoutConfirmation,
                    titleVisibility: .visible
                ) {
                    Button("Terminar sessão", role: .destructive) {
                        Task { await libraryManager.logout() }
                    }
                    Button("Cancelar", role: .cancel) {}
                } message: {
                    Text("Vais precisar de iniciar sessão novamente para acederes à tua biblioteca.")
                }
            }
            .navigationDestination(for: ProfileDestination.self) { destination in
                switch destination {
                case .stats:
                    ReadingStatsView()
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

struct ReadingStatsView: View {
    @EnvironmentObject var libraryManager: LibraryManager
    @AppStorage("booknest_annual_reading_goal") private var annualGoal: Int = 12
    @State private var showLogoutConfirmation = false
    @State private var goalText: String = ""
    @FocusState private var isGoalFieldFocused: Bool

    private var stats: ReadingStats {
        ReadingStats.compute(books: libraryManager.books, userReviews: libraryManager.userReviews)
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 18) {
                VStack(alignment: .leading, spacing: 14) {
                    Text("Meta Anual de Leitura")
                        .font(.headline)

                    HStack(spacing: 18) {
                        ZStack {
                            Circle()
                                .stroke(Color(UIColor.systemFill), lineWidth: 10)
                            Circle()
                                .trim(from: 0, to: stats.goalProgress(target: annualGoal))
                                .stroke(Color.bookNestAccent, style: StrokeStyle(lineWidth: 10, lineCap: .round))
                                .rotationEffect(.degrees(-90))
                            VStack(spacing: 2) {
                                Text("\(stats.readCount)/\(annualGoal)")
                                    .font(.headline.bold())
                                Text("\(Int((stats.goalProgress(target: annualGoal) * 100).rounded()))%")
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                            }
                        }
                        .frame(width: 82, height: 82)
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel("Progresso da meta anual")
                        .accessibilityValue("\(stats.readCount) de \(annualGoal) livros, \(Int((stats.goalProgress(target: annualGoal) * 100).rounded()))%")

                        VStack(alignment: .leading, spacing: 6) {
                            if stats.readCount >= annualGoal {
                                Text("Meta atingida! Parabéns!")
                                    .font(.subheadline.bold())
                                    .foregroundColor(.bookNestAccent)
                            } else {
                                Text("Faltam \(annualGoal - stats.readCount) livro(s) para atingir a meta.")
                                    .font(.subheadline)
                                    .foregroundColor(.secondary)
                            }

                            HStack(spacing: 8) {
                                Text("Meta:")
                                    .font(.subheadline)
                                TextField("12", text: $goalText)
                                    .keyboardType(.numberPad)
                                    .textFieldStyle(.roundedBorder)
                                    .multilineTextAlignment(.center)
                                    .frame(width: 70)
                                    .focused($isGoalFieldFocused)
                                Text("livros")
                                    .font(.subheadline)
                                if isGoalFieldFocused {
                                    Button("OK") {
                                        isGoalFieldFocused = false
                                        goalText = "\(annualGoal)"
                                    }
                                    .font(.subheadline.bold())
                                    .foregroundColor(.bookNestAccent)
                                }
                            }
                        }
                    }
                }
                .padding()
                .background(Color(UIColor.secondarySystemBackground))
                .cornerRadius(14)

                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
                    statCard(title: "Total de livros", value: "\(stats.totalBooks)", icon: "books.vertical.fill", color: .bookNestAccent)
                    statCard(title: "Lidos", value: "\(stats.readCount)", icon: "checkmark.circle.fill", color: .bookNestAccent)
                    statCard(title: "A ler", value: "\(stats.readingCount)", icon: "book.fill", color: .blue)
                    statCard(
                        title: "Avaliação média",
                        value: stats.averageRating.map { String(format: "%.1f ★", $0) } ?? "—",
                        icon: "star.fill",
                        color: .yellow
                    )
                }

                VStack(alignment: .leading, spacing: 12) {
                    Text("Livros por estado")
                        .font(.headline)

                    if stats.totalBooks == 0 {
                        Text("Adiciona livros à tua biblioteca para veres o gráfico por estado.")
                            .font(.subheadline)
                            .foregroundColor(.secondary)
                    } else {
                        Chart(stats.statusBreakdown) { item in
                            BarMark(
                                x: .value("Estado", shortLabel(for: item.status)),
                                y: .value("Livros", item.count)
                            )
                            .foregroundStyle(color(for: item.status))
                            .cornerRadius(6)
                            .accessibilityLabel(item.status.rawValue)
                            .accessibilityValue("\(item.count) livros")
                            .annotation(position: .top) {
                                if item.count > 0 {
                                    Text("\(item.count)")
                                        .font(.caption2.bold())
                                        .foregroundColor(.secondary)
                                }
                            }
                        }
                        .frame(height: 200)
                    }
                }
                .padding()
                .background(Color(UIColor.secondarySystemBackground))
                .cornerRadius(14)

                VStack(alignment: .leading, spacing: 12) {
                    Text("Distribuição de avaliações")
                        .font(.headline)

                    let hasRatings = stats.ratingDistribution.contains { $0.count > 0 }
                    if !hasRatings {
                        Text("Avalia livros para veres a distribuição das tuas estrelas.")
                            .font(.subheadline)
                            .foregroundColor(.secondary)
                    } else {
                        Chart(stats.ratingDistribution) { bucket in
                            BarMark(
                                x: .value("Estrelas", "\(bucket.stars)★"),
                                y: .value("Quantidade", bucket.count)
                            )
                            .foregroundStyle(Color.yellow)
                            .cornerRadius(6)
                            .accessibilityLabel("\(bucket.stars) \(bucket.stars == 1 ? "estrela" : "estrelas")")
                            .accessibilityValue("\(bucket.count) livros")
                            .annotation(position: .top) {
                                if bucket.count > 0 {
                                    Text("\(bucket.count)")
                                        .font(.caption2.bold())
                                        .foregroundColor(.secondary)
                                }
                            }
                        }
                        .frame(height: 180)
                    }
                }
                .padding()
                .background(Color(UIColor.secondarySystemBackground))
                .cornerRadius(14)
            }
            .padding()
        }
        .scrollDismissesKeyboard(.interactively)
        .navigationTitle("Estatísticas")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            goalText = "\(annualGoal)"
        }
        .onChange(of: goalText) { newValue in
            let digits = newValue.filter(\.isNumber)
            if digits != newValue {
                goalText = digits
            }
            if let parsed = Int(digits), parsed > 0 {
                annualGoal = min(999, parsed)
            }
        }
    }

    private func statCard(title: String, value: String, icon: String, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Image(systemName: icon)
                    .foregroundColor(color)
                    .accessibilityHidden(true)
                Spacer()
            }
            Text(value)
                .font(.title2.bold())
            Text(title)
                .font(.caption)
                .foregroundColor(.secondary)
        }
        .padding()
        .background(Color(UIColor.secondarySystemBackground))
        .cornerRadius(12)
        .accessibilityElement(children: .combine)
    }

    private func shortLabel(for status: ReadingStatus) -> String {
        switch status {
        case .interested: return "Interesse"
        case .reading: return "A ler"
        case .read: return "Lido"
        case .dropped: return "Desisti"
        }
    }

    private func color(for status: ReadingStatus) -> Color {
        switch status {
        case .interested: return .orange
        case .reading: return .blue
        case .read: return .bookNestAccent
        case .dropped: return .gray
        }
    }
}

struct MyReviewsListView: View {
    @EnvironmentObject var libraryManager: LibraryManager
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
        .task {
            await libraryManager.refreshUserReviews()
        }
        .refreshable {
            await libraryManager.refreshUserReviews(force: true)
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
                        .foregroundColor(connectionStatus.contains("Ligado") ? .bookNestAccent : .red)
                }
            }
        }
        .scrollDismissesKeyboard(.interactively)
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
        var rows = ["id,title,authors,isbn,status,userRating,coverURL,source,currentPage,totalPages"]
        for book in books {
            let authors = book.authors.joined(separator: "; ")
            let rating = book.userRating.map(String.init) ?? ""
            let cover = book.coverURL?.absoluteString ?? ""
            let source = book.source ?? ""
            let currentPage = book.currentPage.map(String.init) ?? ""
            let totalPages = book.totalPages.map(String.init) ?? ""
            let fields: [String] = [
                book.id,
                book.title,
                authors,
                book.isbn,
                book.status.rawValue,
                rating,
                cover,
                source,
                currentPage,
                totalPages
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

            let rawSource = value(at: "source")
            let source = rawSource.isEmpty ? nil : rawSource

            let rawCurrentPage = value(at: "currentpage")
            let currentPage = Int(rawCurrentPage).flatMap { $0 >= 0 ? $0 : nil }

            let rawTotalPages = value(at: "totalpages")
            let totalPages = Int(rawTotalPages).flatMap { $0 > 0 ? $0 : nil }

            parsedBooks.append(
                Book(
                    id: id,
                    title: title,
                    authors: authors,
                    isbn: isbn,
                    coverURL: coverURL,
                    status: status,
                    userRating: userRating,
                    source: source,
                    currentPage: currentPage,
                    totalPages: totalPages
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
                .disabled(libraryManager.books.isEmpty)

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
                libraryManager.clearLocalCache()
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
                Task { await handleImportFile(url: url) }
            case .failure(let error):
                feedbackMessage = "Erro ao selecionar ficheiro: \(error.localizedDescription)"
            }
        }
    }

    @MainActor
    private func handleImportFile(url: URL) async {
        isProcessingImport = true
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
        isProcessingImport = false
    }
}
