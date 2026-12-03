# BookNest

O **BookNest** é uma aplicação iOS de gestão e acompanhamento de leituras desenvolvida em SwiftUI (`projeto/`, iOS 16.2+), acompanhada por um servidor REST API em Node.js sem dependências externas (`webserver/`). Integra a [API da Open Library](https://openlibrary.org/developers/api) com fallback oficial para a **Biblioteca Nacional de Portugal (BNP) / PORBASE** (URN Dublin Core XML) para ISBNs portugueses, e opcionalmente a [API Google Gemini](https://ai.google.dev/) para recomendações literárias personalizadas com motor local de fallback.

---

## Estrutura do Projeto

```text
projeto_individual/
├── README.md
├── projeto/                                  # Aplicação iOS (SwiftUI, iOS 16.2+)
│   ├── projeto.xcodeproj
│   ├── projeto/
│   │   ├── BookNestApp.swift                 # Ponto de entrada da app e injeção do LibraryManager
│   │   ├── Models.swift                      # User, AuthResponse, ReadingStatus, Book (com origem dinâmica), Review, Recomendações
│   │   ├── Services.swift                    # OpenLibraryService (Open Library + fallback BNP/PORBASE URN XML, estado por API em tempo real)
│   │   ├── RecommendationService.swift       # UserTasteProfile, construção de prompts Gemini, filtragem colaborativa e ranking por géneros
│   │   ├── AuthAndStorage.swift              # ServerConfig, KeychainHelper, AuthSession, AuthService, Repositórios
│   │   ├── LibraryManager.swift              # Estado principal, LibraryCacheStore (TTL + UserDefaults), importação em lote, mutações
│   │   ├── Views.swift                       # ContentView (barra com 5 abas), AuthView, BookCoverImageCache, BookCoverView, StarRatingView, Haptics
│   │   ├── SearchAndRecommendationsViews.swift # PesquisarView & RecomendacoesView
│   │   ├── LibraryViews.swift                # BibliotecaView (pesquisa/ordenação/swipe/contextMenu), detalhes, críticas e ShareLink
│   │   ├── ProfileViews.swift                # PerfilView, ReadingStatsView (Swift Charts), MyReviewsListView, MyLikesView, SettingsView, AIModelSettingsView, DataManagementView (exportação/importação CSV e JSON)
│   │   ├── BarcodeImageTabView.swift         # Aba Código: leitura de código de barras por imagem (Fotos, Ficheiros, Área de Transferência)
│   │   ├── BarcodeScannerView.swift          # VisionKit DataScannerViewController (com fallback no Simulador)
│   │   ├── Assets.xcassets                   # AccentColor adaptativa (Light/Dark) e AppIcon
│   │   └── Info.plist                        # Configuração ATS para desenvolvimento local HTTP e PORBASE
│   └── projetoTests/
│       └── projetoTests.swift                # Testes unitários (Codable, BNP XML, Cache, Filtro/Ordenação, Partilha, CSV/JSON, Estatísticas, Recomendações)
└── webserver/                                # Servidor REST API em Node.js
    ├── server.js                             # Servidor HTTP, autenticação, sessões, livros e avaliações
    ├── package.json                          # Scripts start, dev e test
    ├── data/db.json                          # Base de dados em ficheiro JSON
    └── test/server.test.js                   # Suite de testes end-to-end da API
```

---

## Aplicação iOS (`projeto/`)

### Funcionalidades
- **Autenticação e Isolamento Multi-Utilizador:** Registo e início de sessão com email e palavra-passe; os tokens Bearer são guardados de forma segura no Keychain do iOS (`KeychainHelper`) e o perfil do utilizador em `UserDefaults`.
- **Navegação com 5 Abas:** Barra inferior limpa e sem truncagem (**Pesquisar**, **Código**, **Sugestões**, **Biblioteca**, **Perfil**), seguindo as Apple Human Interface Guidelines.
- **Pesquisa (`Pesquisar`) e Catálogo Português:**
  - Pesquisa na Open Library por título, autor, filtro de assunto (`Todos`, `Ficção`, `Não-ficção`, `Fantasia`, `História`) ou ISBN.
  - Fallback automático para a **Biblioteca Nacional de Portugal (BNP)** e **PORBASE** (`urn.bnportugal.gov.pt` / `urn.porbase.org` em Dublin Core XML) quando um ISBN não existe na Open Library, com indicação em tempo real da API consultada e atribuição dinâmica da origem (`displaySource`) nos detalhes do livro.
- **Leitor de ISBN e Códigos de Barras (`Código`):** Adiciona livros manualmente por ISBN, lê códigos EAN-13/EAN-8 com a câmara via VisionKit (`DataScannerViewController`), ou utiliza a aba **Código** (`BarcodeImageTabView`) para escolher/colar uma imagem (Fotos, Ficheiros ou Área de Transferência) e abrir diretamente o livro.
- **Biblioteca (`Biblioteca`):**
  - Barra de pesquisa sempre visível (título, autor ou ISBN), filtros por estado (`Todos`, `Com interesse`, `A ler`, `Lido`, `Desisti de ler`) e ordenação (`Mais recentes`, `Título (A–Z)`, `Autor (A–Z)`, `Melhor avaliação`, `Estado de leitura`).
  - **Progresso de leitura (`A ler · X%`):** Enquanto um livro está no estado **A ler**, o utilizador pode registar a página atual; o total de páginas (`totalPages`) é obtido automaticamente uma única vez da Open Library (`number_of_pages` / `number_of_pages_median` via `fields`) ou da BNP/PORBASE (`<dc:format>`) e guardado no servidor, apresentando a percentagem junto ao estado na lista da biblioteca.
  - Ações de deslize (*swipe actions* para marcar como lido ou remover com confirmação) e menu de contexto por pressão longa (alterar estado, partilhar ou remover).
- **Cache Local e de Capas:**
  - **Cache da Biblioteca (`LibraryCacheStore`):** Carregamento imediato a partir de `UserDefaults` no arranque e TTL de 5 minutos em memória para evitar pedidos repetidos ao servidor ao mudar de aba (*pull-to-refresh* força sincronização).
  - **Cache de Capas (`BookCoverImageCache`):** Cache em memória e em disco (`Caches/BookCovers`) com pedidos HTTP condicionais (`If-None-Match` / `If-Modified-Since` → `304 Not Modified`), apresentando `"SEM CAPA DISPONÍVEL"` apenas quando não há capa ou o carregamento falha.
- **Avaliações, Críticas e Partilha:** Consulta críticas da comunidade entre diferentes edições (associadas por `bookId` ou título normalizado), cria, edita ou apaga as tuas avaliações de 1–5★ e partilha livros ou críticas através do `ShareLink` nativo.
- **Perfil, Estatísticas e Cópias de Segurança (`Perfil`):**
  - **Meta Anual e Gráficos (`ReadingStatsView`):** Meta anual editável por campo numérico com anel de progresso, cartões de resumo e gráficos **Swift Charts** (`BarMark`) por estado de leitura e distribuição de estrelas.
  - **Exportação e Importação (`DataManagementView`):** Exporta a biblioteca para **CSV** ou **JSON** (`.fileExporter`), importa ficheiros **CSV** ou **JSON** ignorando duplicados automaticamente (`.fileImporter`) e preservando `source`, `currentPage` e `totalPages`, sincroniza manualmente ou limpa a cache local.
- **Conformidade com as Apple HIG:** `AccentColor` adaptativa para Modo Claro e Modo Escuro (`#1E7E3E` / `#5CE08E`), contraste acessível, Dynamic Type (`@ScaledMetric`), suporte para VoiceOver, feedback tátil (`Haptics`), confirmações em ações destrutivas e fecho interativo do teclado ao deslocar listas.

---

### Como são construídos os prompts para as recomendações (`RecommendationService.swift`)

Quando existe uma chave da **API Google Gemini** configurada no Keychain (`Perfil → IA de Recomendações (Gemini)`), a app constrói dinamicamente um *prompt* personalizado em português (`buildGeminiPrompt(...)`) a partir de cinco blocos de contexto antes de chamar o modelo selecionado:

1. **Livros de que o utilizador gostou (`profile.likedBooks`):**
   - Seleciona até **10 livros** da biblioteca com estado `Lido` ou `A ler` (excluindo livros desistidos ou mal avaliados), incluindo título, autores e a avaliação do utilizador (`X/5`) quando existir.
2. **Comentários positivos do utilizador (`userReviews`):**
   - Inclui até **5 críticas** escritas pelo utilizador com classificação `>= 4`, enviando um excerto até **120 caracteres** para captar os temas e o estilo que o leitor valoriza.
3. **Sinais comunitários / Filtragem colaborativa (`findCollaborativeCandidates`):**
   - Procura outros utilizadores no servidor que também avaliaram positivamente (`>= 4`) livros de que o utilizador gostou e extrai até **5 livros** apreciados por esses leitores (ex.: *"apreciado por N leitor(es) que também gostaram de 'X'"*).
4. **Livros a evitar (`profile.dislikedBooks`):**
   - Lista até **5 livros** marcados como `Desisti de ler` ou avaliados com classificação baixa (`<= 2`) para o modelo evitar estilos semelhantes.
5. **Lista de exclusão (`ownedAndExcluded`):**
   - Reúne até **20 títulos** que o utilizador já tem na biblioteca, livros a evitar e sugestões já mostradas anteriormente (`excludingTitles`), permitindo gerar novas sugestões ao rodar recomendações sem repetições.

#### Estrutura do prompt enviado ao Gemini

```text
És um assistente especialista em recomendações literárias para a app BookNest.

Livros de que o utilizador gostou:
- 'East of Eden' de John Steinbeck (5/5)

Comentários positivos do utilizador:
- East of Eden: "Narrativa humana marcante..." (5/5)

Livros apreciados por leitores com gostos semelhantes:
- The Grapes of Wrath (apreciado por 1 leitor(es) que também gostaram de 'East of Eden')

Livros a evitar (desistiu ou avaliou mal):
Nenhum.

NÃO recomendes nenhum destes livros já vistos/na biblioteca:
East of Eden, ...

Recomenda exatamente <count> livros diferentes, de AUTORES DIFERENTES (máximo 1 livro por autor).
Responde APENAS com um array JSON válido neste formato exato:
[
  {"title": "Título do Livro", "author": "Autor", "reason": "Explicação curta de 1 frase em português"}
]
```

#### Pós-processamento e Fallback Local
- A resposta do Gemini é validada por `parseGeminiRecommendations(from:)` (limpando eventuais blocos ` ```json `).
- Cada sugestão é cruzada com a Open Library para obter capa e ISBN e filtrada para garantir que não existem livros repetidos nem mais do que um livro por autor.
- **Fallback automático:** Se não existir chave Gemini, se o limite da API for atingido ou se a rede falhar, a app usa o motor local baseado em filtragem colaborativa comunitária + pesquisa por assuntos e autores favoritos na Open Library.

---

### Como Executar a Aplicação iOS
1. Inicia o servidor backend (ver secção seguinte).
2. Abre `projeto/projeto.xcodeproj` no Xcode (alvo iOS 16.2+).
3. No ecrã de Login (ou em **Perfil → Definições**), configura o URL do servidor:
   - Simulador no mesmo Mac: `http://localhost:3000/api`
   - Predefinição (VM / anfitrião na rede local): `http://192.168.221.1:3000/api`
4. *(Opcional)* Adiciona uma chave da API Google Gemini em **Perfil → IA de Recomendações (Gemini)**.
5. Executa a app (`Cmd+R`) ou corre os testes unitários (`Cmd+U`). No Simulador, alterna entre Modo Claro e Modo Escuro com `Shift+Cmd+A`.

---

## Servidor Web (`webserver/`)

### Arquitetura e Segurança
- **Zero dependências externas:** Construído exclusivamente com módulos nativos do Node.js (`node:http`, `node:fs`, `node:path`, `node:crypto`, `node:url`).
- **Persistência atómica em JSON:** Guarda em `data/db.json` através de ficheiros temporários únicos (`${dbPath}.${uuid}.tmp`) e `fs.renameSync` para evitar escritas parciais ou condições de corrida.
- **Autenticação:** Palavras-passe (mínimo de 6 caracteres) cifradas com `crypto.scryptSync` e *salts* aleatórios de 16 bytes, verificadas com `crypto.timingSafeEqual`.
- **Sessões com expiração:** Tokens Bearer expiram após 30 dias (`SESSION_TTL_MS`) e sessões expiradas são limpas automaticamente.
- **Validação e deduplicação:** Corpos JSON não-objeto e codificações de URL inválidas devolvem `400 Bad Request`; livros são deduplicados por `id` e ISBN normalizado; `userRating` é validado entre `1` e `5`; `POST /api/reviews` é idempotente por `id`.
- **Respostas sanitizadas:** As avaliações omitem `userId` e expõem `isMine` para o utilizador autenticado; apenas o autor pode editar ou apagar a própria avaliação.

### Execução e Testes

```bash
cd webserver
npm start      # Inicia o servidor em 0.0.0.0:3000
npm run dev    # Inicia o servidor com --watch
npm test       # Executa node --test test/server.test.js
```

Variáveis de ambiente opcionais: `PORT` (predefinição `3000`), `HOST` (predefinição `0.0.0.0`), `DB_PATH` (predefinição `./data/db.json`).

### Endpoints da API

| Método | Endpoint | Autenticação | Descrição |
| :--- | :--- | :---: | :--- |
| `GET` | `/api/health` | Não | Estado do servidor e contagem de utilizadores, livros e avaliações |
| `POST` | `/api/auth/register` | Não | Regista `{ name, email, password }` (mín. 6 car.) → `{ token, user }` |
| `POST` | `/api/auth/login` | Não | Inicia sessão `{ email, password }` → `{ token, user }` |
| `POST` | `/api/auth/logout` | Bearer | Revoga o token da sessão atual |
| `GET` | `/api/auth/me` | Bearer | Obtém o perfil do utilizador autenticado |
| `GET` | `/api/books` | Bearer | Lista a biblioteca do utilizador autenticado |
| `GET` | `/api/books/:bookId` | Bearer | Obtém um livro específico da biblioteca do utilizador |
| `POST` | `/api/books` | Bearer | Adiciona um livro à biblioteca (preserva `source`, `currentPage`, `totalPages` e deduplica por `id`/ISBN) |
| `PATCH` | `/api/books/:bookId` | Bearer | Atualiza `status`, `userRating`, `currentPage` e/ou `totalPages` |
| `DELETE` | `/api/books/:bookId` | Bearer | Remove um livro da biblioteca |
| `GET` | `/api/reviews` | Bearer | Lista avaliações (`?bookId=`, `?title=`, `?username=`, `?mine=true`) |
| `POST` | `/api/reviews` | Bearer | Cria uma avaliação (idempotente por `id`) e sincroniza `userRating` |
| `PATCH` | `/api/reviews/:reviewId` | Bearer | Edita a própria avaliação (`content`, `rating`) e sincroniza `userRating` |
| `DELETE` | `/api/reviews/:reviewId` | Bearer | Apaga a própria avaliação e sincroniza `userRating` |

Para mais detalhes sobre o servidor, consulta [webserver/README.md](webserver/README.md).
