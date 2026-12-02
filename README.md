# BookNest

BookNest is an iOS reading-tracker application built with SwiftUI (`projeto/`) paired with a zero-dependency Node.js REST API server (`webserver/`). It integrates the [Open Library API](https://openlibrary.org/developers/api) for book metadata and covers, and optionally the [Google Gemini API](https://ai.google.dev/) for personalized book recommendations with an on-device/local fallback engine.

---

## Project Structure

```text
projeto_individual/
├── README.md
├── projeto/                                  # iOS App (SwiftUI, iOS 16+)
│   ├── projeto.xcodeproj
│   ├── projeto/
│   │   ├── BookNestApp.swift                 # App entry point & LibraryManager injection
│   │   ├── Models.swift                      # User, AuthResponse, ReadingStatus, Book, Review, Recommendations
│   │   ├── Services.swift                    # OpenLibraryService (ISBN lookup, search, subjects)
│   │   ├── RecommendationService.swift       # UserTasteProfile, Gemini integration, collaborative & genre ranking
│   │   ├── AuthAndStorage.swift              # ServerConfig, KeychainHelper, AuthSession, AuthService, Repositories
│   │   ├── LibraryManager.swift              # ObservableObject app state, auth, library & review mutations
│   │   ├── Views.swift                       # ContentView (TabView), AuthView, InicioView
│   │   ├── SearchAndRecommendationsViews.swift # PesquisarView & RecomendacoesView
│   │   ├── LibraryViews.swift                # BibliotecaView, BookDetailView, LibraryBookDetailView, WriteReviewView, ReviewCardView
│   │   ├── ProfileViews.swift                # PerfilView, MyReviewsListView, MyLikesView, SettingsView, AIModelSettingsView, DataManagementView
│   │   ├── BarcodeImageTabView.swift         # Vision-based barcode image picker tab (Photos & Files -> Search)
│   │   ├── BarcodeScannerView.swift          # VisionKit DataScannerViewController (with Simulator fallback)
│   │   └── Info.plist                        # ATS configuration for local HTTP server development
│   └── projetoTests/
│       └── projetoTests.swift                # Unit tests (Codable, LocalBookRepository, TasteProfile, Ranking, Gemini parsing)
└── webserver/                                # Node.js REST API server
    ├── server.js                             # HTTP server, auth, sessions, books & reviews endpoints
    ├── package.json                          # start, dev, test scripts
    ├── data/db.json                          # JSON file database
    └── test/server.test.js                   # End-to-end API test suite
```

---

## iOS App (`projeto/`)

### Features
- **Authentication & Multi-User Isolation:** Register and log in with email/password; Bearer tokens are stored securely in the iOS Keychain (`KeychainHelper`) and user profiles in `UserDefaults`.
- **Home (`Início`):** Quick search shortcut, currently reading / featured books carousel, and navigation shortcuts.
- **Search (`Pesquisar`):** Search Open Library by title or author with subject filters (`Todos`, `Ficção`, `Não-ficção`, `Fantasia`, `História`).
- **ISBN & Barcode Scanner:** Add books manually by ISBN, scan EAN-13/EAN-8 barcodes using VisionKit (`DataScannerViewController`), or use the **Código** tab (`BarcodeImageTabView`) to pick a barcode image from Photos/Files (ideal for the iOS Simulator on a VM) and jump directly to the book in Search.
- **Library (`Biblioteca`):** Filter books by reading status (`Com interesse`, `A ler`, `Lido`, `Desisti de ler`), update status, and remove books.
- **Reviews & Ratings:** Read community reviews across editions (matched by `bookId` or normalized title), and create, edit, or delete your own 1–5★ reviews.
- **Recommendations (`Recomendações`):**
  - **Google Gemini (optional):** Uses your Gemini API key (stored in Keychain) and selected model (e.g., `gemini-3.8-flash`, `gemini-3.6-flash`, `gemini-3.5-flash-lite`, or fetched from the API) with your taste profile and collaborative signals.
  - **Local Fallback:** Automatically falls back to user-based collaborative filtering + Open Library subject/author matching if no Gemini key is configured or the API is unavailable.
- **Profile (`Perfil`):** View your reviews, liked books/reading stats, configure the server URL, manage Gemini AI settings, and clear local cache (`UserDefaults` + `URLCache`).

### Running the App
1. Start the backend server (see below).
2. Open `projeto/projeto.xcodeproj` in Xcode (iOS 16+ target).
3. On the Login screen (or under **Perfil → Definições**), set the server URL:
   - Simulator on the same Mac: `http://localhost:3000/api`
   - Default (VM / LAN host): `http://192.168.221.1:3000/api`
4. *(Optional)* Add a Google Gemini API key under **Perfil → IA de Recomendações (Gemini)**.
5. Run the app (`Cmd+R`) or run the unit tests (`Cmd+U`).

---

## Web Server (`webserver/`)

### Architecture & Security
- **Zero external dependencies:** Built exclusively with Node.js built-in modules (`node:http`, `node:fs`, `node:path`, `node:crypto`, `node:url`).
- **Atomic JSON persistence:** Saves to `data/db.json` via unique temporary files (`${dbPath}.${uuid}.tmp`) and `fs.renameSync` to avoid partial writes or concurrent write races.
- **Authentication:** Passwords (minimum 6 characters) are hashed with `crypto.scryptSync` and random 16-byte salts, verified with `crypto.timingSafeEqual`.
- **Expiring sessions:** Bearer tokens expire after 30 days (`SESSION_TTL_MS`) and expired sessions are pruned automatically.
- **Sanitized responses:** Reviews omit internal `userId` values and expose `isMine` for the authenticated user; only the review author can edit or delete a review.

### Running & Testing

```bash
cd webserver
npm start      # Starts server on 0.0.0.0:3000
npm run dev    # Starts server with --watch
npm test       # Runs node --test test/server.test.js
```

Optional environment variables: `PORT` (default `3000`), `HOST` (default `0.0.0.0`), `DB_PATH` (default `./data/db.json`).

### API Endpoints

| Method | Endpoint | Auth | Description |
| :--- | :--- | :---: | :--- |
| `GET` | `/api/health` | No | Server status and user/book/review counts |
| `POST` | `/api/auth/register` | No | Register `{ name, email, password }` (min 6 chars) → `{ token, user }` |
| `POST` | `/api/auth/login` | No | Login `{ email, password }` → `{ token, user }` |
| `POST` | `/api/auth/logout` | Bearer | Revoke current session token |
| `GET` | `/api/auth/me` | Bearer | Get authenticated user profile |
| `GET` | `/api/books` | Bearer | List authenticated user's library |
| `GET` | `/api/books/:bookId` | Bearer | Get a single book from user's library |
| `POST` | `/api/books` | Bearer | Add a book to user's library |
| `PATCH` | `/api/books/:bookId` | Bearer | Update `status` and/or `userRating` |
| `DELETE` | `/api/books/:bookId` | Bearer | Remove a book from user's library |
| `GET` | `/api/reviews` | Bearer | List reviews (`?bookId=`, `?title=`, `?username=`, `?mine=true`) |
| `POST` | `/api/reviews` | Bearer | Create a review and sync user's `userRating` |
| `PATCH` | `/api/reviews/:reviewId` | Bearer | Edit own review (`content`, `rating`) and sync `userRating` |
| `DELETE` | `/api/reviews/:reviewId` | Bearer | Delete own review and sync `userRating` |

For additional server details, see [webserver/README.md](webserver/README.md).
