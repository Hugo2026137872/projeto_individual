# Servidor Web BookNest

Servidor REST API leve em Node.js para a aplicação iOS BookNest (`projeto/`). Utiliza apenas módulos nativos do Node.js (não precisa de `npm install`) e guarda utilizadores, sessões, livros e avaliações em `data/db.json`.

## Requisitos

- Node.js 18+ (testado com Node.js 26)

## Como Executar o Servidor

```bash
cd webserver
npm start
```

Ou diretamente:

```bash
node server.js
```

Por omissão, o servidor fica à escuta em `0.0.0.0:3000` (prefixo `/api`):
- Na mesma máquina: `http://localhost:3000/api`
- A partir de uma VM macOS / dispositivo na rede local (ex.: anfitrião VMware): `http://192.168.221.1:3000/api`

É possível personalizar a porta ou o caminho da base de dados através de variáveis de ambiente:

```bash
PORT=8080 DB_PATH=./data/custom.json node server.js
```

## Executar Testes

```bash
cd webserver
npm test
```

## Endpoints da API

### Autenticação
- `POST /api/auth/register` — Regista um utilizador (`{ name, email, password }`, palavra-passe mínima de 6 caracteres) e devolve `{ token, user }` (sessão de 30 dias)
- `POST /api/auth/login` — Inicia sessão (`{ email, password }`) e devolve `{ token, user }` (sessão de 30 dias)
- `POST /api/auth/logout` — Revoga o token Bearer atual
- `GET /api/auth/me` — Obtém o utilizador autenticado (`Authorization: Bearer <token>`)

### Biblioteca e Avaliações (requerem `Authorization: Bearer <token>`)
- `GET /api/health` — Estado do servidor e contagens de registos (público)
- `GET /api/books` — Lista os livros guardados do utilizador autenticado
- `GET /api/books/:bookId` — Obtém um livro específico guardado na biblioteca do utilizador
- `POST /api/books` — Adiciona um livro (JSON de `Book`, preservando `source`, `currentPage` e `totalPages`, com deduplicação por `id`/ISBN) à biblioteca do utilizador
- `PATCH /api/books/:bookId` — Atualiza `status`, `userRating`, `currentPage` e/ou `totalPages`
- `DELETE /api/books/:bookId` — Remove um livro da biblioteca do utilizador
- `GET /api/reviews` — Lista avaliações sanitizadas com `isMine` (filtros opcionais `?bookId=...`, `?title=...`, `?username=...` ou `?mine=true`)
- `POST /api/reviews` — Cria uma avaliação como o utilizador autenticado e atualiza o `userRating` do livro
- `PATCH /api/reviews/:reviewId` — Edita a própria avaliação (`content`, `rating`) e sincroniza o `userRating` do livro
- `DELETE /api/reviews/:reviewId` — Apaga a própria avaliação e sincroniza o `userRating` do livro

## Nota sobre a App iOS (HTTP / App Transport Security)

A aplicação Swift usa por omissão `http://192.168.221.1:3000/api` (editável no ecrã de Login ou em **Perfil → Definições**). Como o desenvolvimento local utiliza `http://`, deve confirmar-se que **Allow Arbitrary Loads** (`NSAllowsArbitraryLoads = YES`) ou **Allow Arbitrary Loads in Local Networking** está ativo no separador **Info** do target no Xcode caso o iOS bloqueie pedidos HTTP simples.
