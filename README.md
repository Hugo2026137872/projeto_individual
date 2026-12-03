# BookNest

BookNest is an iOS reading-tracker application built with SwiftUI (`projeto/`, iOS 16.2+) paired with a zero-dependency Node.js REST API server (`webserver/`). It integrates the [Open Library API](https://openlibrary.org/developers/api) with an official **Biblioteca Nacional de Portugal (BNP) / PORBASE** URN Dublin Core XML fallback for Portuguese ISBNs, and optionally the [Google Gemini API](https://ai.google.dev/) for personalized book recommendations with an on-device/local fallback engine.

---

## Project Structure

```text
projeto_individual/
├── README.md
├── projeto/                                  # iOS App (SwiftUI, iOS 16.2+)
│   ├── projeto.xcodeproj
│   ├── projeto/
│   │   ├── BookNestApp.swift                 # App entry point & LibraryManager injection
│   │   ├── Models.swift                      # User, AuthResponse, ReadingStatus, Book (with dynamic source), Review, Recommendations
│   │   ├── Services.swift                    # OpenLibraryService (Open Library + BNP/PORBASE URN XML fallback, live status callbacks)
│   │   ├── RecommendationService.swift       # UserTasteProfile, Gemini integration, collaborative & genre ranking
│   │   ├── AuthAndStorage.swift              # ServerConfig, KeychainHelper, AuthSession, AuthService, Repositories
│   │   ├── LibraryManager.swift              # ObservableObject app state, LibraryCacheStore (TTL + UserDefaults), bulk import, mutations
│   │   ├── Views.swift                       # ContentView (5-tab bar), AuthView, BookCoverImageCache, BookCoverView, StarRatingView, Haptics
│   │   ├── SearchAndRecommendationsViews.swift # PesquisarView & RecomendacoesView
│   │   ├── LibraryViews.swift                # BibliotecaView (search/sort/swipe/contextMenu), detail/review views, ShareLink formatting
│   │   ├── ProfileViews.swift                # PerfilView, ReadingStatsView (Swift Charts), MyReviewsListView, MyLikesView, SettingsView, AIModelSettingsView, DataManagementView (CSV/JSON export & import)
│   │   ├── BarcodeImageTabView.swift         # Vision-based barcode image picker tab (Photos, Files, Clipboard -> Search)
│   │   ├── BarcodeScannerView.swift          # VisionKit DataScannerViewController (with Simulator fallback)
│   │   ├── Assets.xcassets                   # Adaptive Light/Dark AccentColor & AppIcon
│   │   └── Info.plist                        # ATS configuration for local HTTP server & PORBASE development
│   └── projetoTests/
│       └── projetoTests.swift                # Unit tests (Codable, BNP XML, Cache, Filter/Sort, Share, CSV/JSON Export & Import, Stats, Recommendations)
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
- **5-Tab Navigation:** Clean, non-truncated tab bar (**Pesquisar**, **Código**, **Sugestões**, **Biblioteca**, **Perfil**) following Apple Human Interface Guidelines.
- **Search (`Pesquisar`) & Portuguese Catalog Fallback:**
  - Search Open Library by title, author, subject filter (`Todos`, `Ficção`, `Não-ficção`, `Fantasia`, `História`), or ISBN.
  - Automatically falls back to **Biblioteca Nacional de Portugal (BNP)** and **PORBASE** (`urn.bnportugal.gov.pt` / `urn.porbase.org` Dublin Core XML) when an ISBN is not indexed in Open Library, with live per-API progress status updates and dynamic source attribution (`displaySource`) on book details.
- **ISBN & Barcode Scanner (`Código`):** Add books manually by ISBN, scan EAN-13/EAN-8 barcodes using VisionKit (`DataScannerViewController`), or use the **Código** tab (`BarcodeImageTabView`) to pick/paste a barcode image (Photos, Files, Clipboard) and jump directly to the book.
- **Library (`Biblioteca`):**
  - Always-visible search bar (title, author, ISBN), status filter chips (`Todos`, `Com interesse`, `A ler`, `Lido`, `Desisti de ler`), and sorting (`Mais recentes`, `Título (A–Z)`, `Autor (A–Z)`, `Melhor avaliação`, `Estado de leitura`).
  - Swipe actions (mark as read, remove with confirmation) and long-press context menus (change status, share, remove).
- **Offline-Friendly Caching:**
  - **Library Cache (`LibraryCacheStore`):** Instant startup hydration from `UserDefaults` and a 5-minute in-memory TTL so switching tabs does not repeatedly re-fetch from the server (pull-to-refresh forces a fresh sync).
  - **Cover Image Cache (`BookCoverImageCache`):** Memory + disk cache in `Caches/BookCovers` with conditional HTTP requests (`If-None-Match` / `If-Modified-Since` → `304 Not Modified`), falling back to a `"SEM CAPA DISPONÍVEL"` placeholder only when no cover exists or loading fails.
- **Reviews, Ratings & Sharing:** Read community reviews across editions (matched by `bookId` or normalized title), create/edit/delete your own 1–5★ reviews, and share books or reviews via native `ShareLink`.
- **Suggestions (`Sugestões`):**
  - **Google Gemini (optional):** Uses your Gemini API key (stored in Keychain) and selected model with your taste profile and collaborative signals.
  - **Local Fallback:** Automatically falls back to user-based collaborative filtering + Open Library subject/author matching if no Gemini key is configured or the API is unavailable.
- **Profile, Stats & Backup (`Perfil`):**
  - **Annual Reading Goal & Swift Charts (`ReadingStatsView`):** Editable annual reading goal with progress ring, 2×2 KPI summary, and `BarMark` charts for books by status and rating distribution.
  - **Backup & Restore (`DataManagementView`):** Export your library to **CSV** or **JSON** (`.fileExporter`), import **CSV** or **JSON** with automatic duplicate skipping (`.fileImporter`), sync manually, or clear local caches.
- **Apple HIG Polish:** Adaptive Light/Dark `AccentColor` (`#1E7E3E` / `#5CE08E`) and button tint, Dynamic Type (`@ScaledMetric`), VoiceOver labels/grouping, `Haptics` feedback, destructive confirmation dialogs, and interactive keyboard dismissal.

### Running the App
1. Start the backend server (see below).
2. Open `projeto/projeto.xcodeproj` in Xcode (iOS 16.2+ target).
3. On the Login screen (or under **Perfil → Definições**), set the server URL:
   - Simulator on the same Mac: `http://localhost:3000/api`
   - Default (VM / LAN host): `http://192.168.221.1:3000/api`
4. *(Optional)* Add a Google Gemini API key under **Perfil → IA de Recomendações (Gemini)**.
5. Run the app (`Cmd+R`) or run the unit tests (`Cmd+U`). Toggle Dark Mode in Simulator with `Shift+Cmd+A`.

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
