import { DatabaseSync } from "node:sqlite";
import { describe, expect, it } from "vitest";
import worker from "../src/index";
import { nameKey, parseVote, quantile, RATINGS, RatingsBook, summarize, type RatingsStorage, type Vote } from "../src/ratings";
import { MemoryKV } from "./helpers";

// The players' ratings (docs/assistant.md §11): one vote per account and game, the lists of a game's
// regions and consoles together, nothing said of a few votes, and the endpoints. The book runs on
// node's own SQLite.

function storage(): RatingsStorage {
  const db = new DatabaseSync(":memory:");
  return {
    sql: {
      // A statement runs at once on Cloudflare, whether its rows are read or not.
      exec: (query, ...bindings) => {
        const rows = db.prepare(query).all(...bindings) as Record<string, unknown>[];
        return { toArray: () => rows };
      },
    },
    transactionSync: (closure) => {
      db.exec("BEGIN");
      try {
        const result = closure();
        db.exec("COMMIT");
        return result;
      } catch (error) {
        db.exec("ROLLBACK");
        throw error;
      }
    },
  };
}

const voter = (n: number) => n.toString(16).padStart(64, "0");
const PS5 = "NPWR10001_00";
const PS4 = "NPWR10002_00";
const OTHER = "NPWR10003_00";
const vote = (difficulty: number, extra: Partial<Vote> = {}): Vote => ({ game: PS5, name: "Emberfall", shape: "30-12-4", difficulty, ...extra });

function setUp() {
  const store = storage();
  const book = new RatingsBook({ storage: store });
  const RATINGS_BINDING = { idFromName: (name: string) => name, get: () => ({ fetch: (url: string, init: RequestInit) => book.fetch(new Request(url, init)) }) };
  const env = { ATTEST: new MemoryKV(), QUOTA: new MemoryKV(), GUIDES: new MemoryKV(), RATINGS: RATINGS_BINDING, TOKEN_KEY: "a key", DEV_TOKEN: "secret", ASSISTANT_ENABLED: "false" };
  const ask = async (method: string, path: string, body?: unknown, headers: Record<string, string> = { "x-platina-dev": "secret" }) => {
    const request = new Request(`https://plati.example${path}`, { method, headers, body: body === undefined ? undefined : JSON.stringify(body) });
    // From Russia, with Plati off: the ratings need no model.
    Object.defineProperty(request, "cf", { value: { country: "RU" } });
    const response = await worker.fetch(request, env as never, {} as never);
    return { status: response.status, body: (await response.json()) as any };
  };
  return { book, store, env, ask, summary: async (game = PS5) => (await ask("GET", `/v1/ratings?ids=${game}`)).body.ratings[0] };
}

describe("numbers", () => {
  it("says only the count of a few votes", () => {
    expect(summarize(PS5, [1, 2, 3, 4].map((difficulty) => ({ difficulty, hours: 10 })))).toEqual({ game: PS5, count: 4 });
  });

  it("gives the average, the levels and the hours of the middle half", () => {
    const votes = [3, 4, 4, 5, 2].map((difficulty, i) => ({ difficulty, hours: [40, 34, 900, 36, 52][i]! }));
    // The console left on for 900 hours moves none of the three far.
    expect(summarize(PS5, votes)).toEqual({ game: PS5, count: 5, average: 3.6, levels: [0, 1, 1, 2, 1], hours: { median: 40, low: 36, high: 52 } });
  });

  it("keeps the hours back until enough votes have them", () => {
    const votes = [3, 4, 4, 5, 2].map((difficulty, i) => ({ difficulty, hours: i < 4 ? 40 : null }));
    expect(summarize(PS5, votes).hours).toBeUndefined();
  });

  it("reads a quantile between two values", () => {
    expect(quantile([10, 20], 0.5)).toBe(15);
    expect(quantile([7], 0.75)).toBe(7);
  });

  it("compares names without marks, case and console", () => {
    expect(nameKey("Marvel’s Spider-Man™ 2")).toBe(nameKey("MARVEL'S SPIDER MAN 2"));
    expect(nameKey("Emberfall for PS4 & PS5")).toBe("emberfall");
    expect(nameKey("Ведьмак 3: Дикая Охота")).toBe("ведьмак 3 дикая охота");
  });

  it("takes only a well-formed vote", () => {
    expect(parseVote(vote(3, { hours: 38.5 }))).toEqual(vote(3, { hours: 38.5 }));
    for (const bad of [{ difficulty: 0 }, { difficulty: 6 }, { difficulty: 2.5 }, { game: "x" }, { name: " " }, { hours: 0 }, { hours: 1e9 }, { shape: "a" }]) {
      expect(parseVote({ ...vote(3), ...bad })).toBeUndefined();
    }
  });
});

describe("votes", () => {
  it("counts an account once: a new vote takes the old one's place", async () => {
    const { ask, summary } = setUp();
    await ask("POST", "/v1/ratings", { voter: voter(1), votes: [vote(2)] });
    await ask("POST", "/v1/ratings", { voter: voter(1), votes: [vote(5)] });
    expect(await summary()).toEqual({ game: PS5, count: 1 });
    expect((await ask("POST", "/v1/ratings/mine", { voter: voter(1) })).body).toEqual({ votes: [{ game: PS5, difficulty: 5 }] });
  });

  it("counts a game's PS4 and PS5 lists together, and an account once over both", async () => {
    const { ask, summary } = setUp();
    await ask("POST", "/v1/ratings", { voter: voter(1), votes: [vote(2)] });
    await ask("POST", "/v1/ratings", { voter: voter(2), votes: [vote(3, { game: PS4, name: "EMBERFALL™" })] });
    await ask("POST", "/v1/ratings", { voter: voter(1), votes: [vote(4, { game: PS4 })] });
    expect((await summary()).count).toBe(2);
    expect((await summary(PS4)).count).toBe(2);
  });

  it("finds a game by its name in either language", async () => {
    const { ask, summary } = setUp();
    await ask("POST", "/v1/ratings", { voter: voter(1), votes: [vote(2)] });
    await ask("POST", "/v1/ratings", { voter: voter(2), votes: [vote(2, { name: "Пепел" })] });
    await ask("POST", "/v1/ratings", { voter: voter(3), votes: [vote(2, { name: "Пепел", game: PS4 })] });
    expect((await summary()).count).toBe(3);
  });

  it("joins a game met under two names once a vote ties them, the later vote of an account kept", async () => {
    const { ask, summary } = setUp();
    const at = (n: number, votes: Vote[]) => ask("POST", "/v1/ratings", { voter: voter(n), votes });
    await at(1, [vote(1)]);
    await at(1, [vote(5, { game: PS4, name: "Пепел" })]);
    await at(2, [vote(2)]);
    expect((await summary()).count).toBe(2);
    expect((await summary(PS4)).count).toBe(1);
    await at(3, [vote(3, { name: "Пепел" })]);
    expect((await summary()).count).toBe(3);
    expect(await summary(PS4)).toEqual({ game: PS4, count: 3 });
    expect((await ask("POST", "/v1/ratings/mine", { voter: voter(1) })).body.votes).toHaveLength(1);
  });

  it("keeps the hours when the other console's vote has none", async () => {
    const { ask } = setUp();
    await ask("POST", "/v1/ratings", { voter: voter(1), votes: [vote(5, { hours: 80 })] });
    await ask("POST", "/v1/ratings", { voter: voter(1), votes: [vote(4, { game: PS4 })] });
    expect((await ask("POST", "/v1/ratings/mine", { voter: voter(1) })).body.votes).toEqual([{ game: PS4, difficulty: 4, hours: 80 }]);
  });

  it("stores neither the account's code nor the install's key", async () => {
    const { store, ask } = setUp();
    await ask("POST", "/v1/ratings", { voter: voter(1), votes: [vote(2)] });
    const [row] = store.sql.exec("SELECT voter, caller FROM votes").toArray();
    expect(row!.voter).toMatch(/^[0-9a-f]{64}$/);
    expect(row!.voter).not.toBe(voter(1));
  });

  it("keeps a remake of the same name apart from its original", async () => {
    const { ask, summary } = setUp();
    await ask("POST", "/v1/ratings", { voter: voter(1), votes: [vote(2)] });
    await ask("POST", "/v1/ratings", { voter: voter(2), votes: [vote(2, { game: OTHER, shape: "9-2-1" })] });
    await ask("POST", "/v1/ratings", { voter: voter(3), votes: [vote(2, { game: PS4, shape: undefined })] });
    expect((await summary()).count).toBe(1);
    expect((await summary(OTHER)).count).toBe(1);
    expect((await summary(PS4)).count).toBe(1);
  });

  it("answers a vote with the game's numbers, the vote counted", async () => {
    const { ask } = setUp();
    for (let i = 1; i < RATINGS.minVotes; i++) await ask("POST", "/v1/ratings", { voter: voter(i), votes: [vote(4)] });
    const { status, body } = await ask("POST", "/v1/ratings", { voter: voter(5), votes: [vote(2)] });
    expect(status).toBe(200);
    expect(body.ratings).toEqual([{ game: PS5, count: 5, average: 3.6, levels: [0, 1, 0, 4, 0] }]);
  });

  it("takes back one vote, or all of an account's", async () => {
    const { ask, summary } = setUp();
    await ask("POST", "/v1/ratings", { voter: voter(1), votes: [vote(2), vote(3, { game: OTHER, name: "Hollowmere" })] });
    await ask("POST", "/v1/ratings", { voter: voter(2), votes: [vote(2)] });
    await ask("DELETE", "/v1/ratings", { voter: voter(1), game: PS5 });
    expect((await ask("POST", "/v1/ratings/mine", { voter: voter(1) })).body.votes).toHaveLength(1);
    await ask("DELETE", "/v1/ratings", { voter: voter(1) });
    expect((await ask("POST", "/v1/ratings/mine", { voter: voter(1) })).body.votes).toEqual([]);
    expect(await summary()).toEqual({ game: PS5, count: 1 });
    expect((await summary(OTHER)).count).toBe(0);
  });

  it("lets one install vote for a few accounts only", async () => {
    const { book } = setUp();
    const send = (n: number) =>
      book.fetch(new Request("https://ratings/vote", { method: "POST", body: JSON.stringify({ caller: "key:a", voter: voter(n), votes: [vote(3)] }) }));
    for (let i = 1; i <= RATINGS.votersPerKey; i++) expect((await send(i)).status).toBe(200);
    expect((await send(9)).status).toBe(429);
    // Its own accounts still can.
    expect((await send(1)).status).toBe(200);
  });
});

describe("the endpoints", () => {
  it("refuses a vote that is not from the app, and lets anyone read", async () => {
    const { ask } = setUp();
    const body = { voter: voter(1), votes: [vote(3)] };
    expect((await ask("POST", "/v1/ratings", body, {})).status).toBe(401);
    expect((await ask("POST", "/v1/ratings/mine", { voter: voter(1) }, {})).status).toBe(401);
    expect((await ask("DELETE", "/v1/ratings", { voter: voter(1) }, {})).status).toBe(401);
    expect((await ask("GET", `/v1/ratings?ids=${PS5}`, undefined, {})).status).toBe(200);
  });

  it("refuses what is malformed", async () => {
    const { ask } = setUp();
    expect((await ask("GET", "/v1/ratings?ids=")).status).toBe(400);
    expect((await ask("GET", "/v1/ratings?ids=NPWR1,x")).status).toBe(400);
    expect((await ask("POST", "/v1/ratings", { voter: "me", votes: [vote(3)] })).status).toBe(400);
    expect((await ask("POST", "/v1/ratings", { voter: voter(1), votes: [] })).status).toBe(400);
    expect((await ask("POST", "/v1/ratings", { voter: voter(1), votes: [vote(3), vote(7)] })).status).toBe(400);
    expect((await ask("PUT", "/v1/ratings", {})).status).toBe(405);
  });

  it("says so where the book is not set up", async () => {
    const { env, ask } = setUp();
    delete (env as Record<string, unknown>).RATINGS;
    expect((await ask("GET", `/v1/ratings?ids=${PS5}`)).status).toBe(503);
  });
});
