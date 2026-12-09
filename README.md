# BookNest

O **BookNest** é uma aplicação iOS nativa de gestão e acompanhamento de leituras desenvolvida em **SwiftUI** (`iOS 16.2+`), acompanhada por um servidor REST API em **Node.js** sem dependências externas (`webserver/`). Integra a [Open Library API](https://openlibrary.org/developers/api), a **Biblioteca Nacional de Portugal (BNP) / PORBASE** para ISBNs portugueses e, opcionalmente, a [Google Gemini API](https://ai.google.dev/) para recomendações personalizadas.

---

## Capturas de Ecrã

<table>
  <tr>
    <td align="center"><img src="docs/screenshots/search.png" width="210" alt="Pesquisar" /><br /><sub><b>Pesquisar</b></sub></td>
    <td align="center"><img src="docs/screenshots/barcode.png" width="210" alt="Ler Código" /><br /><sub><b>Ler Código (ISBN)</b></sub></td>
    <td align="center"><img src="docs/screenshots/recommendations.png" width="210" alt="Recomendações IA" /><br /><sub><b>Recomendações IA</b></sub></td>
    <td align="center"><img src="docs/screenshots/library.png" width="210" alt="Biblioteca" /><br /><sub><b>Biblioteca</b></sub></td>
  </tr>
  <tr>
    <td align="center"><img src="docs/screenshots/book-detail.png" width="210" alt="Detalhes e Críticas" /><br /><sub><b>Detalhes e Críticas</b></sub></td>
    <td align="center"><img src="docs/screenshots/stats.png" width="210" alt="Estatísticas" /><br /><sub><b>Estatísticas (Swift Charts)</b></sub></td>
    <td align="center"><img src="docs/screenshots/dark-mode.png" width="210" alt="Modo Escuro" /><br /><sub><b>Modo Escuro</b></sub></td>
    <td></td>
  </tr>
</table>

---

## Funcionalidades Principais

- **Autenticação e Multi-Utilizador:** Registo e login com email/palavra-passe; tokens Bearer guardados no **Keychain** do iOS e sessões com expiração de 30 dias no servidor.
- **Pesquisa e Catálogo Português:** Pesquisa por título, autor, assunto ou ISBN na Open Library, com fallback automático para a **BNP / PORBASE** (Dublin Core XML) em ISBNs portugueses e carregamento automático de sinopses nos detalhes do livro.
- **Leitura de Códigos de Barras (`Código`):** Leitura via câmara (`VisionKit`) ou a partir de imagens (Galeria, Ficheiros ou Área de Transferência) com pré-processamento CoreImage e fallback OCR (`Vision`).
- **Biblioteca e Progresso de Leitura:** Pesquisa local, filtros por estado (`Com interesse`, `A ler`, `Lido`, `Desisti de ler`), ordenação, ações de deslize, menu de contexto e progresso por página (`A ler · X%`).
- **Avaliações e Partilha:** Criar, editar e apagar críticas de 1–5★, consultar críticas da comunidade e partilhar livros via `ShareLink`.
- **Recomendações Personalizadas:** Usa a API **Google Gemini** com base nos livros apreciados, críticas positivas e filtragem colaborativa entre utilizadores, com fallback automático para um motor local quando não há chave ou rede.
- **Estatísticas e Backup:** Meta anual de leitura, gráficos com **Swift Charts**, exportação/importação da biblioteca em **CSV** e **JSON**, e cache local de dados e capas.
- **Design Apple HIG:** Barra com 5 abas, `AccentColor` adaptativa (Modo Claro/Escuro), Dynamic Type, VoiceOver e feedback tátil.

---

## Recomendações com IA (`RecommendationService.swift`)

Quando existe uma chave da **API Google Gemini** configurada no Keychain (`Perfil → IA de Recomendações (Gemini)`), a app constrói dinamicamente um *prompt* personalizado em português (`buildGeminiPrompt(...)`) a partir de cinco blocos de contexto:

1. **Livros apreciados (`profile.likedBooks`):** até 10 livros marcados como `Lido` ou `A ler` (com título, autores e avaliação).
2. **Críticas positivas (`userReviews`):** até 5 comentários do utilizador com classificação `>= 4` (excerto até 120 caracteres).
3. **Filtragem colaborativa (`findCollaborativeCandidates`):** até 5 livros apreciados por outros utilizadores que também avaliaram positivamente (`>= 4`) livros da biblioteca.
4. **Livros a evitar (`profile.dislikedBooks`):** até 5 livros marcados como `Desisti de ler` ou com classificação `<= 2`.
5. **Lista de exclusão (`ownedAndExcluded`):** até 20 títulos já presentes na biblioteca, evitados ou já sugeridos anteriormente.

### Estrutura do prompt enviado ao Gemini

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

A resposta JSON é validada (`parseGeminiRecommendations`), enriquecida com capa e ISBN via Open Library e deduplicada por autor. Sem chave Gemini, em caso de erro de rede ou limite da API, a app recorre automaticamente ao motor local (filtragem colaborativa + assuntos/autores favoritos).

---

## Como Executar

### 1. Servidor Web (`webserver/`)
Requer **Node.js 18+**. Não precisa de `npm install` (usa apenas módulos nativos do Node.js).

```bash
cd webserver
npm start      # Inicia a API em http://0.0.0.0:3000
npm run dev    # Modo desenvolvimento com --watch
npm test       # Executa os testes end-to-end da API
```

Variáveis de ambiente opcionais: `PORT` (`3000`), `HOST` (`0.0.0.0`), `DB_PATH` (`./data/db.json`).
A lista completa de endpoints está documentada em [webserver/README.md](webserver/README.md).

### 2. Aplicação iOS (`projeto/`)
1. Iniciar o servidor backend.
2. Abrir `projeto/projeto.xcodeproj` no Xcode (alvo **iOS 16.2+**).
3. No ecrã de Login (ou em **Perfil → Definições**), definir o URL do servidor:
   - Simulador no mesmo Mac: `http://localhost:3000/api`
   - Anfitrião na rede local / VM: `http://192.168.221.1:3000/api`
4. *(Opcional)* Adicionar uma chave da API Google Gemini em **Perfil → IA de Recomendações (Gemini)**.
5. Executar a app (`Cmd+R`) ou correr os testes unitários (`Cmd+U`).

---

## Estrutura do Projeto

```text
projeto_individual/
├── README.md
├── docs/screenshots/             # Capturas de ecrã da aplicação
├── projeto/                      # Aplicação iOS (SwiftUI, iOS 16.2+)
│   ├── projeto.xcodeproj
│   ├── projeto/                  # Models, Services, Repositories, Views e Assets
│   └── projetoTests/             # Testes unitários (XCTest)
└── webserver/                    # Servidor REST API em Node.js (zero dependências)
    ├── server.js                 # Autenticação, livros, avaliações e persistência JSON
    ├── data/db.json              # Base de dados local
    ├── test/server.test.js       # Testes end-to-end da API
    └── README.md                 # Documentação detalhada dos endpoints
```
