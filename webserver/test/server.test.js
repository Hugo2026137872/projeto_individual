import test from "node:test";
import assert from "node:assert/strict";
import fs from "node:fs";
import os from "node:os";
import path from "node:path";
import { createServer } from "../server.js";

async function startTestServer() {
  const tempDir = fs.mkdtempSync(path.join(os.tmpdir(), "booknest-test-"));
  const dbPath = path.join(tempDir, "db.json");
  const server = createServer({ dbPath, silent: true });

  await new Promise((resolve) => server.listen(0, "127.0.0.1", resolve));
  const address = server.address();
  const baseURL = `http://127.0.0.1:${address.port}/api`;

  return {
    baseURL,
    dbPath,
    cleanup: async () => {
      await new Promise((resolve) => server.close(resolve));
      fs.rmSync(tempDir, { recursive: true, force: true });
    }
  };
}

test("BookNest auth, multi-user library isolation, and reviews", async () => {
  const { baseURL, dbPath, cleanup } = await startTestServer();

  try {
    // 1. Health check works without auth
    const healthRes = await fetch(`${baseURL}/health`);
    assert.equal(healthRes.status, 200);
    const health = await healthRes.json();
    assert.equal(health.status, "ok");

    // 2. Protected endpoints require auth
    const unauthBooksRes = await fetch(`${baseURL}/books`);
    assert.equal(unauthBooksRes.status, 401);

    // 2.5 Password shorter than 6 chars rejected
    const shortPwRes = await fetch(`${baseURL}/auth/register`, {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({
        name: "Curta",
        email: "curta@example.com",
        password: "12345"
      })
    });
    assert.equal(shortPwRes.status, 400);

    // 3. Register User 1
    const reg1Res = await fetch(`${baseURL}/auth/register`, {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({
        name: "Maria Silva",
        email: "maria@example.com",
        password: "secret123"
      })
    });
    assert.equal(reg1Res.status, 201);
    const reg1 = await reg1Res.json();
    assert.ok(reg1.token);
    assert.equal(reg1.user.name, "Maria Silva");
    assert.equal(reg1.user.email, "maria@example.com");

    // Duplicate email rejected
    const dupRes = await fetch(`${baseURL}/auth/register`, {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({
        name: "Outra Maria",
        email: "maria@example.com",
        password: "password"
      })
    });
    assert.equal(dupRes.status, 409);

    // 4. Register User 2
    const reg2Res = await fetch(`${baseURL}/auth/register`, {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({
        name: "João Costa",
        email: "joao@example.com",
        password: "password2"
      })
    });
    assert.equal(reg2Res.status, 201);
    const reg2 = await reg2Res.json();

    // 5. Login User 1 with wrong password fails, right password succeeds
    const badLoginRes = await fetch(`${baseURL}/auth/login`, {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ email: "maria@example.com", password: "wrong" })
    });
    assert.equal(badLoginRes.status, 401);

    const loginRes = await fetch(`${baseURL}/auth/login`, {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ email: "maria@example.com", password: "secret123" })
    });
    assert.equal(loginRes.status, 200);
    const loginData = await loginRes.json();
    const mariaToken = loginData.token;
    const joaoToken = reg2.token;

    // 6. Verify /auth/me
    const meRes = await fetch(`${baseURL}/auth/me`, {
      headers: { Authorization: `Bearer ${mariaToken}` }
    });
    assert.equal(meRes.status, 200);
    const me = await meRes.json();
    assert.equal(me.email, "maria@example.com");

    // 7. Maria adds a book to her library; João's library remains empty
    const sampleBook = {
      id: "9780132350884",
      title: "Clean Code",
      authors: ["Robert C. Martin"],
      isbn: "9780132350884",
      coverURL: "https://covers.openlibrary.org/b/id/123-M.jpg",
      status: "Com interesse",
      userRating: null
    };

    const createBookRes = await fetch(`${baseURL}/books`, {
      method: "POST",
      headers: {
        "Content-Type": "application/json",
        Authorization: `Bearer ${mariaToken}`
      },
      body: JSON.stringify(sampleBook)
    });
    assert.equal(createBookRes.status, 201);

    const mariaBooks = await (await fetch(`${baseURL}/books`, {
      headers: { Authorization: `Bearer ${mariaToken}` }
    })).json();
    assert.equal(mariaBooks.length, 1);

    const joaoBooks = await (await fetch(`${baseURL}/books`, {
      headers: { Authorization: `Bearer ${joaoToken}` }
    })).json();
    assert.deepEqual(joaoBooks, []);

    // 8. Fetch individual book from Maria's library
    const getBookRes = await fetch(`${baseURL}/books/${sampleBook.id}`, {
      headers: { Authorization: `Bearer ${mariaToken}` }
    });
    assert.equal(getBookRes.status, 200);
    const fetchedBook = await getBookRes.json();
    assert.equal(fetchedBook.title, "Clean Code");

    // 9. Update book status
    const patchRes = await fetch(`${baseURL}/books/${sampleBook.id}`, {
      method: "PATCH",
      headers: {
        "Content-Type": "application/json",
        Authorization: `Bearer ${mariaToken}`
      },
      body: JSON.stringify({ status: "A ler" })
    });
    assert.equal(patchRes.status, 200);
    assert.equal((await patchRes.json()).status, "A ler");

    // 10. Maria posts a review; check ?mine=true and ?bookId=...
    const reviewRes = await fetch(`${baseURL}/reviews`, {
      method: "POST",
      headers: {
        "Content-Type": "application/json",
        Authorization: `Bearer ${mariaToken}`
      },
      body: JSON.stringify({
        bookId: sampleBook.id,
        bookTitle: sampleBook.title,
        content: "Excelente livro!",
        rating: 5
      })
    });
    assert.equal(reviewRes.status, 201);
    const createdReview = await reviewRes.json();
    assert.equal(createdReview.username, "Maria Silva");
    assert.equal(createdReview.bookTitle, "Clean Code");
    assert.equal(createdReview.isMine, true);
    assert.equal("userId" in createdReview, false);

    const mariaMineReviews = await (await fetch(`${baseURL}/reviews?mine=true`, {
      headers: { Authorization: `Bearer ${mariaToken}` }
    })).json();
    assert.equal(mariaMineReviews.length, 1);

    const joaoMineReviews = await (await fetch(`${baseURL}/reviews?mine=true`, {
      headers: { Authorization: `Bearer ${joaoToken}` }
    })).json();
    assert.deepEqual(joaoMineReviews, []);

    const bookReviews = await (await fetch(`${baseURL}/reviews?bookId=${sampleBook.id}`, {
      headers: { Authorization: `Bearer ${joaoToken}` }
    })).json();
    assert.equal(bookReviews.length, 1);
    assert.equal(bookReviews[0].isMine, false);
    assert.equal("userId" in bookReviews[0], false);

    // Another user searching by a different edition ISBN / work key still gets Maria's review via title
    const crossEditionReviews = await (
      await fetch(`${baseURL}/reviews?bookId=OL15398867W&title=${encodeURIComponent("Clean Code")}`, {
        headers: { Authorization: `Bearer ${joaoToken}` }
      })
    ).json();
    assert.equal(crossEditionReviews.length, 1);
    assert.equal(crossEditionReviews[0].username, "Maria Silva");
    assert.equal(crossEditionReviews[0].isMine, false);

    // Maria's book userRating was synced
    const mariaBookAfterReview = await (await fetch(`${baseURL}/books/${sampleBook.id}`, {
      headers: { Authorization: `Bearer ${mariaToken}` }
    })).json();
    assert.equal(mariaBookAfterReview.userRating, 5);

    // 10.5 Non-owner cannot edit or delete Maria's review
    const forbiddenPatch = await fetch(`${baseURL}/reviews/${createdReview.id}`, {
      method: "PATCH",
      headers: {
        "Content-Type": "application/json",
        Authorization: `Bearer ${joaoToken}`
      },
      body: JSON.stringify({ content: "Hacked", rating: 1 })
    });
    assert.equal(forbiddenPatch.status, 403);

    const forbiddenDelete = await fetch(`${baseURL}/reviews/${createdReview.id}`, {
      method: "DELETE",
      headers: { Authorization: `Bearer ${joaoToken}` }
    });
    assert.equal(forbiddenDelete.status, 403);

    // Owner can edit review and userRating syncs
    const editReviewRes = await fetch(`${baseURL}/reviews/${createdReview.id}`, {
      method: "PATCH",
      headers: {
        "Content-Type": "application/json",
        Authorization: `Bearer ${mariaToken}`
      },
      body: JSON.stringify({ content: "Muito bom mesmo!", rating: 4 })
    });
    assert.equal(editReviewRes.status, 200);
    const editedReview = await editReviewRes.json();
    assert.equal(editedReview.content, "Muito bom mesmo!");
    assert.equal(editedReview.rating, 4);
    assert.equal(editedReview.isMine, true);

    const mariaBookAfterEdit = await (await fetch(`${baseURL}/books/${sampleBook.id}`, {
      headers: { Authorization: `Bearer ${mariaToken}` }
    })).json();
    assert.equal(mariaBookAfterEdit.userRating, 4);

    // Owner can delete review and userRating resets to null
    const deleteReviewRes = await fetch(`${baseURL}/reviews/${createdReview.id}`, {
      method: "DELETE",
      headers: { Authorization: `Bearer ${mariaToken}` }
    });
    assert.equal(deleteReviewRes.status, 204);

    const mariaBookAfterDelete = await (await fetch(`${baseURL}/books/${sampleBook.id}`, {
      headers: { Authorization: `Bearer ${mariaToken}` }
    })).json();
    assert.equal(mariaBookAfterDelete.userRating, null);

    // Re-create review for persistence checks below
    const recreateReviewRes = await fetch(`${baseURL}/reviews`, {
      method: "POST",
      headers: {
        "Content-Type": "application/json",
        Authorization: `Bearer ${mariaToken}`
      },
      body: JSON.stringify({
        bookId: sampleBook.id,
        bookTitle: sampleBook.title,
        content: "Excelente livro!",
        rating: 5
      })
    });
    assert.equal(recreateReviewRes.status, 201);

    // 11. Logout invalidates token, but keeps user's books & reviews intact upon re-login
    const logoutRes = await fetch(`${baseURL}/auth/logout`, {
      method: "POST",
      headers: { Authorization: `Bearer ${mariaToken}` }
    });
    assert.equal(logoutRes.status, 204);

    const meAfterLogout = await fetch(`${baseURL}/auth/me`, {
      headers: { Authorization: `Bearer ${mariaToken}` }
    });
    assert.equal(meAfterLogout.status, 401);

    const reloginRes = await fetch(`${baseURL}/auth/login`, {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ email: "maria@example.com", password: "secret123" })
    });
    assert.equal(reloginRes.status, 200);
    const reloginData = await reloginRes.json();

    const mariaBooksAfterRelogin = await (await fetch(`${baseURL}/books`, {
      headers: { Authorization: `Bearer ${reloginData.token}` }
    })).json();
    assert.equal(mariaBooksAfterRelogin.length, 1);
    assert.equal(mariaBooksAfterRelogin[0].title, "Clean Code");

    const mariaReviewsAfterRelogin = await (await fetch(`${baseURL}/reviews?mine=true`, {
      headers: { Authorization: `Bearer ${reloginData.token}` }
    })).json();
    assert.equal(mariaReviewsAfterRelogin.length, 1);

    // 12. Verify persistence on disk
    const persisted = JSON.parse(fs.readFileSync(dbPath, "utf8"));
    assert.equal(persisted.users.length, 2);
    assert.equal(persisted.books.length, 1);
    assert.equal(persisted.reviews.length, 1);

    // 13. Expired session token in db.json is rejected with 401
    persisted.sessions["expired-test-token"] = {
      userId: persisted.users[0].id,
      expiresAt: Date.now() - 1000
    };
    fs.writeFileSync(dbPath, JSON.stringify(persisted, null, 2), "utf8");

    const tempDir2Server = createServer({ dbPath, silent: true });
    await new Promise((resolve) => tempDir2Server.listen(0, "127.0.0.1", resolve));
    try {
      const addr2 = tempDir2Server.address();
      const expiredRes = await fetch(`http://127.0.0.1:${addr2.port}/api/auth/me`, {
        headers: { Authorization: "Bearer expired-test-token" }
      });
      assert.equal(expiredRes.status, 401);
    } finally {
      await new Promise((resolve) => tempDir2Server.close(resolve));
    }
  } finally {
    await cleanup();
  }
});

test("BookNest API edge cases & bug regressions", async () => {
  const { baseURL, cleanup } = await startTestServer();
  try {
    const regRes = await fetch(`${baseURL}/auth/register`, {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({
        name: "Ana Costa",
        email: "ana@example.com",
        password: "password123"
      })
    });
    assert.equal(regRes.status, 201);
    const { token } = await regRes.json();

    // 1. Non-object JSON body returns 400 (not 500)
    const nullBodyRes = await fetch(`${baseURL}/books`, {
      method: "POST",
      headers: {
        "Content-Type": "application/json",
        Authorization: `Bearer ${token}`
      },
      body: "null"
    });
    assert.equal(nullBodyRes.status, 400);

    const arrayBodyRes = await fetch(`${baseURL}/auth/login`, {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: "[]"
    });
    assert.equal(arrayBodyRes.status, 400);

    // 2. Malformed URL encoding returns 400 (not 500)
    const badEncodingRes = await fetch(`${baseURL}/books/%E0%A4%A`, {
      headers: { Authorization: `Bearer ${token}` }
    });
    assert.equal(badEncodingRes.status, 400);

    // 3. Book.source is preserved and out-of-range userRating is nulled
    const bnpBook = {
      id: "9789895821402",
      title: "A Piada Infinita",
      authors: ["Wallace, David Foster"],
      isbn: "978-989-582-140-2",
      coverURL: null,
      status: "A ler",
      userRating: 99,
      source: "Biblioteca Nacional de Portugal"
    };
    const addRes = await fetch(`${baseURL}/books`, {
      method: "POST",
      headers: {
        "Content-Type": "application/json",
        Authorization: `Bearer ${token}`
      },
      body: JSON.stringify(bnpBook)
    });
    assert.equal(addRes.status, 201);
    const added = await addRes.json();
    assert.equal(added.source, "Biblioteca Nacional de Portugal");
    assert.equal(added.userRating, null);

    // 4. Duplicate book with different id but same normalized ISBN returns existing 200
    const dupRes = await fetch(`${baseURL}/books`, {
      method: "POST",
      headers: {
        "Content-Type": "application/json",
        Authorization: `Bearer ${token}`
      },
      body: JSON.stringify({
        id: "OL-WORK-999",
        title: "A Piada Infinita",
        authors: ["David Foster Wallace"],
        isbn: "9789895821402",
        coverURL: null,
        status: "Com interesse"
      })
    });
    assert.equal(dupRes.status, 200);
    const allBooks = await (await fetch(`${baseURL}/books`, {
      headers: { Authorization: `Bearer ${token}` }
    })).json();
    assert.equal(allBooks.length, 1);
    assert.equal(allBooks[0].source, "Biblioteca Nacional de Portugal");

    // 4.5 PATCH /api/books/:bookId updates currentPage and totalPages
    const progressRes = await fetch(`${baseURL}/books/${bnpBook.id}`, {
      method: "PATCH",
      headers: {
        "Content-Type": "application/json",
        Authorization: `Bearer ${token}`
      },
      body: JSON.stringify({ currentPage: 600, totalPages: 1198 })
    });
    assert.equal(progressRes.status, 200);
    const updatedProgress = await progressRes.json();
    assert.equal(updatedProgress.currentPage, 600);
    assert.equal(updatedProgress.totalPages, 1198);

    // Lowering totalPages alone clamps existing currentPage to the new totalPages
    const lowerTotalRes = await fetch(`${baseURL}/books/${bnpBook.id}`, {
      method: "PATCH",
      headers: {
        "Content-Type": "application/json",
        Authorization: `Bearer ${token}`
      },
      body: JSON.stringify({ totalPages: 300 })
    });
    assert.equal(lowerTotalRes.status, 200);
    const loweredTotalBook = await lowerTotalRes.json();
    assert.equal(loweredTotalBook.totalPages, 300);
    assert.equal(loweredTotalBook.currentPage, 300);

    const fetchedLoweredBook = await (await fetch(`${baseURL}/books/${bnpBook.id}`, {
      headers: { Authorization: `Bearer ${token}` }
    })).json();
    assert.equal(fetchedLoweredBook.totalPages, 300);
    assert.equal(fetchedLoweredBook.currentPage, 300);

    // 5. Retrying POST /api/reviews with same id is idempotent (200, no duplicate)
    const reviewId = "11111111-1111-1111-1111-111111111111";
    const r1 = await fetch(`${baseURL}/reviews`, {
      method: "POST",
      headers: {
        "Content-Type": "application/json",
        Authorization: `Bearer ${token}`
      },
      body: JSON.stringify({
        id: reviewId,
        bookId: bnpBook.id,
        bookTitle: bnpBook.title,
        content: "Obra monumental.",
        rating: 5
      })
    });
    assert.equal(r1.status, 201);

    const r2 = await fetch(`${baseURL}/reviews`, {
      method: "POST",
      headers: {
        "Content-Type": "application/json",
        Authorization: `Bearer ${token}`
      },
      body: JSON.stringify({
        id: reviewId,
        bookId: bnpBook.id,
        bookTitle: bnpBook.title,
        content: "Obra monumental.",
        rating: 5
      })
    });
    assert.equal(r2.status, 200);
    const reviews = await (await fetch(`${baseURL}/reviews?mine=true`, {
      headers: { Authorization: `Bearer ${token}` }
    })).json();
    assert.equal(reviews.length, 1);
  } finally {
    await cleanup();
  }
});
