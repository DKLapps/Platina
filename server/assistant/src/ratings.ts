// The players' own ratings of platinums (docs/assistant.md §11): how hard it was, 1 to 5, and the
// hours it took. No model is called.
//
//   GET    /v1/ratings?ids=NPWR1_00,NPWR2_00   what the players say of these games
//   POST   /v1/ratings        {voter, votes: [{game, name, shape?, difficulty, hours?}]}
//   POST   /v1/ratings/mine   {voter}          the person's own votes (a new phone)
//   DELETE /v1/ratings        {voter, game?}   takes back one vote, or all of them
//
// Everything but the GET carries an App Attest assertion over its body. The voter is a code the app
// makes of the PSN account's number (SHA-256), so an account votes once for a game from any phone;
// the number itself never comes here. The votes keep an HMAC of the code and of the install's key, so
// the stored votes alone lead to nobody. That the platinum is earned the app checks, not the server.
//
// All votes live in one SQLite-backed Durable Object. A game has an id of our own (`work`): the
// trophy lists of its regions and of PS4 and PS5 lead to it, by the list's id first, then by the
// name with the number of trophies of each metal. The votes outlive any of Sony's ids that way.

import { CommentsDesk } from "./comments";
import type { Env } from "./config";
import { isValidGameId } from "./validate";

export const RATINGS = {
  /** The average and the levels show from this many votes on, the hours too. */
  minVotes: 5,
  /** Games in one question, votes in one request. */
  maxGames: 50,
  /** PSN accounts one install may vote for. */
  votersPerKey: 3,
  /** Votes of one account. */
  votesPerVoter: 3000,
  maxHours: 5000,
} as const;

const MAX_BODY = 32 * 1024;

/** A game as the app names it. */
export interface GameRef {
  game: string;
  name: string;
  /** Bronze, silver and gold trophies of the base game: "30-12-4". */
  shape?: string;
}

export interface Vote extends GameRef {
  difficulty: number;
  hours?: number;
}

export interface RatingSummary {
  game: string;
  count: number;
  average?: number;
  /** Votes for each level, 1 to 5. */
  levels?: number[];
  hours?: { median: number; low: number; high: number };
}

export interface OwnVote {
  game: string;
  difficulty: number;
  hours?: number;
}

const json = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), { status, headers: { "content-type": "application/json", "cache-control": "no-store" } });
const fail = (status: number, code: string, extra: Record<string, unknown> = {}) => json({ error: code, ...extra }, status);

// MARK: - The endpoints

export type Authenticate = (request: Request, bytes: Uint8Array) => Promise<string | Response>;

export const isVoter = (value: unknown): value is string => typeof value === "string" && /^[0-9a-f]{64}$/.test(value);

/** What is kept in place of a code: the same for the same code, and worth nothing without the server's
 * secret. With another TOKEN_KEY the votes would lose their owners: it is made once. */
export async function seal(secret: string, value: string): Promise<string> {
  const encoder = new TextEncoder();
  const key = await crypto.subtle.importKey("raw", encoder.encode(`ratings:${secret}`), { name: "HMAC", hash: "SHA-256" }, false, ["sign"]);
  return [...new Uint8Array(await crypto.subtle.sign("HMAC", key, encoder.encode(value)))].map((byte) => byte.toString(16).padStart(2, "0")).join("");
}

/** The game a vote or a comment is about, or undefined. */
export function parseGame(value: unknown): GameRef | undefined {
  if (!value || typeof value !== "object") return undefined;
  const { game, name, shape } = value as Record<string, unknown>;
  if (typeof game !== "string" || !isValidGameId(game)) return undefined;
  if (typeof name !== "string" || name.trim().length === 0 || name.length > 200) return undefined;
  if (shape !== undefined && (typeof shape !== "string" || !/^\d{1,3}-\d{1,3}-\d{1,3}$/.test(shape))) return undefined;
  return { game, name, ...(shape ? { shape } : {}) };
}

/** A vote as it came, or undefined: nothing in it is trusted. */
export function parseVote(value: unknown): Vote | undefined {
  const ref = parseGame(value);
  if (!ref) return undefined;
  const { difficulty, hours } = value as Record<string, unknown>;
  if (typeof difficulty !== "number" || !Number.isInteger(difficulty) || difficulty < 1 || difficulty > 5) return undefined;
  if (hours !== undefined && (typeof hours !== "number" || !Number.isFinite(hours) || hours < 1 || hours > RATINGS.maxHours)) return undefined;
  return { ...ref, difficulty, ...(hours ? { hours } : {}) };
}

/** Answers /v1/ratings and /v1/ratings/mine, or null for another path. */
export async function handleRatings(request: Request, env: Env, authenticate: Authenticate): Promise<Response | null> {
  const url = new URL(request.url);
  const isMine = url.pathname === "/v1/ratings/mine";
  if (url.pathname !== "/v1/ratings" && !isMine) return null;
  if (isMine ? request.method !== "POST" : !["GET", "POST", "DELETE"].includes(request.method)) return fail(405, "method");
  const ratings = env.RATINGS;
  if (!ratings || !env.TOKEN_KEY) return fail(503, "ratings_unavailable");
  const call = (name: string, payload: unknown) =>
    ratings.get(ratings.idFromName("all"), { locationHint: "weur" }).fetch(`https://ratings/${name}`, {
      method: "POST",
      headers: { "content-type": "application/json" },
      body: JSON.stringify(payload),
    });
  // The book's answer as our own: its headers are not the app's business.
  const pass = async (answer: Response) => json(await answer.json(), answer.status);

  if (request.method === "GET") {
    const ids = [...new Set((url.searchParams.get("ids") ?? "").split(",").filter(Boolean))];
    if (ids.length === 0 || ids.length > RATINGS.maxGames || !ids.every(isValidGameId)) return fail(400, "invalid", { reason: "ids" });
    return pass(await call("summaries", { games: ids }));
  }

  const bytes = new Uint8Array(await request.arrayBuffer());
  if (bytes.length > MAX_BODY) return fail(400, "invalid", { reason: "too_large" });
  let body: Record<string, unknown>;
  try {
    const parsed: unknown = JSON.parse(new TextDecoder().decode(bytes));
    if (!parsed || typeof parsed !== "object" || Array.isArray(parsed)) throw new Error();
    body = parsed as Record<string, unknown>;
  } catch {
    return fail(400, "invalid", { reason: "json" });
  }
  const caller = await authenticate(request, bytes);
  if (caller instanceof Response) return caller;
  if (!isVoter(body.voter)) return fail(400, "invalid", { reason: "voter" });

  const voter = await seal(env.TOKEN_KEY, `voter:${body.voter}`);

  if (isMine) return pass(await call("mine", { voter }));
  if (request.method === "DELETE") {
    if (body.game !== undefined && (typeof body.game !== "string" || !isValidGameId(body.game))) return fail(400, "invalid", { reason: "game" });
    return pass(await call("remove", { voter, game: body.game }));
  }
  if (!Array.isArray(body.votes) || body.votes.length === 0 || body.votes.length > RATINGS.maxGames) return fail(400, "invalid", { reason: "votes" });
  const votes = body.votes.map(parseVote);
  if (!votes.every((vote): vote is Vote => vote !== undefined)) return fail(400, "invalid", { reason: "votes" });
  return pass(await call("vote", { caller: caller === "dev" ? caller : await seal(env.TOKEN_KEY, `caller:${caller}`), voter, votes }));
}

// MARK: - The book of votes

/** The part of Durable Object storage the book uses (node's own SQLite in the tests). */
export interface RatingsStorage {
  sql: { exec(query: string, ...bindings: (string | number | null)[]): { toArray(): Record<string, unknown>[] } };
  transactionSync<T>(closure: () => T): T;
}

/** A name to compare by: letters and digits of any alphabet, no marks, no console at its end. */
export function nameKey(name: string): string {
  return name
    // The marks first: NFKD writes ™ out as "TM".
    .replace(/[™®©]/gu, "")
    .normalize("NFKD")
    .replace(/\p{M}/gu, "")
    .toLowerCase()
    .replace(/[^\p{L}\p{N}]+/gu, " ")
    .replace(/( (for )?ps[45])+\s*$/u, "")
    .trim();
}

/** The value a share of the way through sorted numbers, between two of them if it falls there. */
export function quantile(sorted: number[], share: number): number {
  const at = (sorted.length - 1) * share;
  const low = Math.floor(at);
  const from = sorted[low]!;
  return from + ((sorted[low + 1] ?? from) - from) * (at - low);
}

const round = (value: number, digits: number) => Number(value.toFixed(digits));

/** What the players say of one game, from its votes. */
export function summarize(game: string, votes: { difficulty: number; hours: number | null }[]): RatingSummary {
  const count = votes.length;
  // Fewer votes would say little of the game and too much of who voted.
  if (count < RATINGS.minVotes) return { game, count };
  const levels = [0, 0, 0, 0, 0];
  for (const vote of votes) levels[vote.difficulty - 1]! += 1;
  const hours = votes.flatMap((vote) => (vote.hours === null ? [] : [vote.hours])).sort((a, b) => a - b);
  return {
    game,
    count,
    average: round(votes.reduce((sum, vote) => sum + vote.difficulty, 0) / count, 2),
    levels,
    // The median and the middle half: a console left on overnight does not move them.
    ...(hours.length >= RATINGS.minVotes
      ? { hours: { median: round(quantile(hours, 0.5), 1), low: round(quantile(hours, 0.25), 1), high: round(quantile(hours, 0.75), 1) } }
      : {}),
  };
}

export class RatingsBook {
  private readonly storage: RatingsStorage;
  private readonly now: () => number;
  /** The comments stand on the same games (comments.ts). */
  private readonly comments: CommentsDesk;

  constructor(state: { storage: RatingsStorage }, _env?: unknown, now: () => number = () => Date.now()) {
    this.storage = state.storage;
    this.now = typeof now === "function" ? now : () => Date.now();
    for (const statement of [
      "CREATE TABLE IF NOT EXISTS works (id INTEGER PRIMARY KEY AUTOINCREMENT, name TEXT NOT NULL)",
      "CREATE TABLE IF NOT EXISTS lists (list TEXT PRIMARY KEY, work INTEGER NOT NULL)",
      "CREATE TABLE IF NOT EXISTS names (name TEXT PRIMARY KEY, work INTEGER NOT NULL)",
      `CREATE TABLE IF NOT EXISTS votes (work INTEGER NOT NULL, voter TEXT NOT NULL, list TEXT NOT NULL, difficulty INTEGER NOT NULL,
        hours REAL, caller TEXT NOT NULL, at INTEGER NOT NULL, PRIMARY KEY (work, voter))`,
      "CREATE INDEX IF NOT EXISTS votes_voter ON votes (voter)",
      "CREATE INDEX IF NOT EXISTS votes_caller ON votes (caller, voter)",
    ]) {
      this.storage.sql.exec(statement);
    }
    this.comments = new CommentsDesk(state.storage, this.now, { find: (list, name, shape) => this.work(list) ?? this.named(name, shape), make: (game) => this.workFor(game) });
  }

  private rows<T>(query: string, ...bindings: (string | number | null)[]): T[] {
    return this.storage.sql.exec(query, ...bindings).toArray() as T[];
  }

  /** The Worker's calls: POST /vote, /summaries, /mine, /remove, and /comments/… */
  async fetch(request: Request): Promise<Response> {
    const { pathname } = new URL(request.url);
    if (pathname.startsWith("/comments/")) return this.comments.answer(pathname.slice("/comments/".length), await request.json());
    const body = (await request.json()) as { caller: string; voter: string; votes: Vote[]; games: string[]; game?: string };
    switch (pathname) {
      case "/vote":
        return this.vote(body.caller, body.voter, body.votes);
      case "/summaries":
        return json({ ratings: this.summaries(body.games) });
      case "/mine":
        return json({ votes: this.mine(body.voter) });
      case "/remove":
        this.remove(body.voter, body.game);
        return json({ ok: true });
      default:
        return json({ error: "not_found" }, 404);
    }
  }

  private vote(caller: string, voter: string, votes: Vote[]): Response {
    if (caller !== "dev") {
      const others = this.rows("SELECT DISTINCT voter FROM votes WHERE caller = ? AND voter != ? LIMIT ?", caller, voter, RATINGS.votersPerKey);
      if (others.length >= RATINGS.votersPerKey) return json({ error: "limit", reason: "voters" }, 429);
    }
    const [{ total }] = this.rows<{ total: number }>("SELECT COUNT(*) AS total FROM votes WHERE voter = ?", voter) as [{ total: number }];
    if (total + votes.length > RATINGS.votesPerVoter) return json({ error: "limit", reason: "votes" }, 429);

    this.storage.transactionSync(() => {
      for (const vote of votes) {
        // A second vote for the same game, from its other list too, takes the first one's place; the
        // hours stay where the new one has none.
        this.storage.sql.exec(
          `INSERT INTO votes (work, voter, list, difficulty, hours, caller, at) VALUES (?, ?, ?, ?, ?, ?, ?)
            ON CONFLICT (work, voter) DO UPDATE SET list = excluded.list, difficulty = excluded.difficulty,
              hours = COALESCE(excluded.hours, hours), caller = excluded.caller, at = excluded.at`,
          this.workFor(vote), voter, vote.game, vote.difficulty, vote.hours ?? null, caller, this.now(),
        );
      }
    });
    return json({ ratings: this.summaries(votes.map((vote) => vote.game)) });
  }

  /** Another list of the game: the same name with the same trophies. */
  private named(name?: string, shape?: string): number | undefined {
    const key = name && shape ? nameKey(name) : "";
    return key ? this.rows<{ work: number }>("SELECT work FROM names WHERE name = ?", `${key}|${shape}`)[0]?.work : undefined;
  }

  private work(list: string): number | undefined {
    return this.rows<{ work: number }>("SELECT work FROM lists WHERE list = ?", list)[0]?.work;
  }

  /** The game's id of our own: its list's, else that of the same name and trophies, else a new one. */
  private workFor(vote: GameRef): number {
    // Without the trophies two games of one name (a remake and its original) would become one.
    const key = nameKey(vote.name);
    const name = vote.shape && key ? `${key}|${vote.shape}` : undefined;
    const named = name ? this.rows<{ work: number }>("SELECT work FROM names WHERE name = ?", name)[0]?.work : undefined;
    let work = this.work(vote.game) ?? named;
    // Met under two names before anything tied them together: one game from here on.
    if (work !== undefined && named !== undefined && named !== work) this.merge(named, work);
    if (work === undefined) work = this.rows<{ id: number }>("INSERT INTO works (name) VALUES (?) RETURNING id", vote.name.trim())[0]!.id;
    this.storage.sql.exec("INSERT OR IGNORE INTO lists (list, work) VALUES (?, ?)", vote.game, work);
    // The same list under its Russian name: another way to find it.
    if (name) this.storage.sql.exec("INSERT OR IGNORE INTO names (name, work) VALUES (?, ?)", name, work);
    return work;
  }

  /** Moves a game's lists, names and votes to another id; of an account's two votes the later stays. */
  private merge(from: number, to: number): void {
    const { sql } = this.storage;
    sql.exec(
      `DELETE FROM votes WHERE work = ? AND voter IN (SELECT a.voter FROM votes a JOIN votes b ON a.voter = b.voter
        WHERE a.work = ? AND b.work = ? AND b.at >= a.at)`,
      from, from, to,
    );
    sql.exec("DELETE FROM votes WHERE work = ? AND voter IN (SELECT voter FROM votes WHERE work = ?)", to, from);
    for (const table of ["votes", "lists", "names", "comments"]) sql.exec(`UPDATE ${table} SET work = ? WHERE work = ?`, to, from);
    sql.exec("DELETE FROM works WHERE id = ?", from);
  }

  private summaries(games: string[]): RatingSummary[] {
    return games.map((game) => {
      const work = this.work(game);
      return summarize(game, work === undefined ? [] : this.rows("SELECT difficulty, hours FROM votes WHERE work = ?", work));
    });
  }

  private mine(voter: string): OwnVote[] {
    return this.rows<{ list: string; difficulty: number; hours: number | null }>("SELECT list, difficulty, hours FROM votes WHERE voter = ? ORDER BY at DESC", voter).map(
      ({ list, difficulty, hours }) => ({ game: list, difficulty, ...(hours === null ? {} : { hours }) }),
    );
  }

  private remove(voter: string, game: string | undefined): void {
    if (game === undefined) {
      this.storage.sql.exec("DELETE FROM votes WHERE voter = ?", voter);
      return;
    }
    const work = this.work(game);
    if (work !== undefined) this.storage.sql.exec("DELETE FROM votes WHERE voter = ? AND work = ?", voter, work);
  }
}
