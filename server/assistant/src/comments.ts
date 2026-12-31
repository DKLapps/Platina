// The players' comments on games (docs/assistant.md §12): a thread under a game, one level of replies,
// under the writer's PSN ID. No model is called.
//
//   GET    /v1/comments?game=NPWR1_00&name=…&shape=30-12-4&before=120   20 comments with their replies, the
//                                      newest first; by the name and trophies another console's list finds them
//   POST   /v1/comments         {voter, name, about, platinum, text, to?}   write, or answer `to`
//   DELETE /v1/comments         {voter, id?}               the person's own: one, or all of them
//   POST   /v1/comments/report  {voter, id, reason}        spam, abuse, spoiler, other, block
//   POST   /v1/comments/unblock {voter, author}            shows an author again
//   POST   /v1/comments/me      {voter, name}              is the person banned, a moderator
//   POST   /v1/comments/queue   {voter, name}              a moderator's: the reported ones
//   POST   /v1/comments/decide  {voter, name, id, action}  a moderator's: keep, remove, ban
//
// Everything but the GET carries an App Attest assertion over its body. `voter` is the ratings' code of
// the account; it is kept under a seal of its own, so the table does not tie a name to its votes. The
// others see `author`, a code made from it: the app hides the authors a person blocked by it, and the
// blocked cannot reach the person's phone with a push.
//
// The app says who the person is; App Attest proves it is the app, not that PSN told it the truth (a phone
// that trusts its owner's proxy can be told otherwise). So a moderator's name is not enough: the seat goes to
// the first install that comes with it and to no other (`seats`).
//
// App Review 1.2: words and links are refused before a comment is kept (moderate.ts), two people's
// reports hide it until a moderator decides, and the moderator gets a push for each report.

import type { Env } from "./config";
import { cleanText, refusal } from "./moderate";
import { isVoter, parseGame, seal, type Authenticate, type GameRef, type RatingsStorage } from "./ratings";
import { isValidGameId } from "./validate";

export const COMMENTS = {
  page: 20,
  /** Replies one comment takes. */
  replies: 200,
  /** Reports of different people that hide a comment until a moderator looks. */
  reportsToHide: 2,
  perDay: 30,
  /** Between two comments of one author. */
  pause: 10_000,
  /** The same words again within this are the same comment: the app asked twice. */
  repeat: 10 * 60_000,
  /** PSN accounts one install may write from. */
  authorsPerKey: 3,
  reportsPerDay: 50,
  queue: 100,
  /** What its author took back after a report waits this long for the moderator. */
  withdrawn: 7 * 24 * 3_600_000,
} as const;

const DAY = 24 * 3_600_000;
const MAX_BODY = 8 * 1024;
const REASONS = ["spam", "abuse", "spoiler", "other", "block"] as const;
const ACTIONS = ["keep", "remove", "ban"] as const;
type Reason = (typeof REASONS)[number];
type Action = (typeof ACTIONS)[number];

export interface Comment {
  id: number;
  at: number;
  /** Taken away, with answers left under it: nothing else is told. */
  removed?: true;
  author?: string;
  name?: string;
  platinum?: boolean;
  text?: string;
  /** A reply to a reply: whose. */
  to?: string;
  replies?: Comment[];
}

export interface Reported {
  id: number;
  at: number;
  game: string;
  gameName: string;
  name: string;
  text: string;
  hidden: boolean;
  reasons: Partial<Record<Reason, number>>;
}

/** A push the Worker sends after the book has answered: `device` is the watcher's id (watcher.ts), `writer`
 * whose it is: another account may have signed in on that phone since. */
export interface Notice {
  device: string;
  writer: string;
  kind: "reply" | "report";
  game: string;
  gameName: string;
  name: string;
  text: string;
}

const json = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), { status, headers: { "content-type": "application/json", "cache-control": "no-store" } });
const fail = (status: number, code: string, extra: Record<string, unknown> = {}) => json({ error: code, ...extra }, status);

// MARK: - The endpoints

/** The code the app makes of an account's number (`RatingVoter`). */
export async function voterCode(accountId: string): Promise<string> {
  const digest = await crypto.subtle.digest("SHA-256", new TextEncoder().encode(`platina.ratings:${accountId}`));
  return [...new Uint8Array(digest)].map((byte) => byte.toString(16).padStart(2, "0")).join("");
}

const isId = (value: unknown): value is number => typeof value === "number" && Number.isSafeInteger(value) && value > 0;
/** Sony's own rule for an online id, and its old short ones. */
const isName = (value: unknown): value is string => typeof value === "string" && /^[A-Za-z0-9_-]{2,16}$/.test(value);

/** What the others know an author by: the app makes the same of its own code. */
export async function authorCode(voter: string): Promise<string> {
  const digest = await crypto.subtle.digest("SHA-256", new TextEncoder().encode(`platina.comments:${voter}`));
  return [...new Uint8Array(digest).slice(0, 12)].map((byte) => byte.toString(16).padStart(2, "0")).join("");
}

/** The seats as the secret lists them: "Name", or "Name:2" to give the seat to a new phone. */
const seats = (env: Env) =>
  (env.MODERATORS ?? "")
    .split(",")
    .map((one) => one.trim().toLowerCase())
    .filter(Boolean);

const seatOf = (env: Env, name: unknown) => (isName(name) ? seats(env).find((seat) => seat.split(":")[0] === name.toLowerCase()) : undefined);

/** The account's mark on its comments, kept in place of its code. */
export const writerSeal = (key: string, voter: string) => seal(key, `writer:${voter}`);

/** Answers /v1/comments and what is under it, or null for another path. */
export async function handleComments(request: Request, env: Env, ctx: Pick<ExecutionContext, "waitUntil">, authenticate: Authenticate): Promise<Response | null> {
  const url = new URL(request.url);
  const match = /^\/v1\/comments(?:\/(report|unblock|me|queue|decide))?$/.exec(url.pathname);
  if (!match) return null;
  const route = match[1];
  if (route ? request.method !== "POST" : !["GET", "POST", "DELETE"].includes(request.method)) return fail(405, "method");
  const ratings = env.RATINGS;
  if (!ratings || !env.TOKEN_KEY) return fail(503, "comments_unavailable");
  const call = (name: string, payload: unknown) =>
    ratings.get(ratings.idFromName("all"), { locationHint: "weur" }).fetch(`https://ratings/comments/${name}`, {
      method: "POST",
      headers: { "content-type": "application/json" },
      body: JSON.stringify(payload),
    });
  // The book's answer as our own, its notices sent on the way.
  const pass = async (answer: Response) => {
    const { notices, ...body } = (await answer.json()) as { notices?: Notice[] };
    if (notices?.length) ctx.waitUntil(notify(env, notices));
    return json(body, answer.status);
  };

  if (request.method === "GET") {
    const game = url.searchParams.get("game");
    const before = url.searchParams.get("before");
    if (!game || !isValidGameId(game)) return fail(400, "invalid", { reason: "game" });
    const name = url.searchParams.get("name") ?? undefined;
    const shape = url.searchParams.get("shape") ?? undefined;
    if ((name || shape) && !parseGame({ game, name: name || "-", shape })) return fail(400, "invalid", { reason: "about" });
    if (before !== null && !/^\d{1,15}$/.test(before)) return fail(400, "invalid", { reason: "before" });
    return pass(await call("list", { game, name, shape, before: before === null ? undefined : Number(before) }));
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
  const key = await authenticate(request, bytes);
  if (key instanceof Response) return key;
  if (!isVoter(body.voter)) return fail(400, "invalid", { reason: "voter" });

  const who = {
    writer: await writerSeal(env.TOKEN_KEY, body.voter),
    caller: key === "dev" ? key : await seal(env.TOKEN_KEY, `writer-key:${key}`),
    // Where a push for this install goes; the id leads to its watcher alone, not back to the key.
    device: env.WATCHERS ? env.WATCHERS.idFromName(key).toString() : null,
  };

  if (request.method === "DELETE") {
    if (body.id !== undefined && !isId(body.id)) return fail(400, "invalid", { reason: "id" });
    return pass(await call("erase", { ...who, id: body.id }));
  }
  switch (route) {
    case "report":
      if (!isId(body.id) || !REASONS.includes(body.reason as Reason)) return fail(400, "invalid", { reason: "report" });
      return pass(await call("report", { ...who, id: body.id, reason: body.reason, seats: seats(env) }));
    case "unblock":
      if (typeof body.author !== "string" || !/^[0-9a-f]{24}$/.test(body.author)) return fail(400, "invalid", { reason: "author" });
      return pass(await call("unblock", { ...who, author: body.author }));
    case "me":
      return pass(await call("me", { ...who, seat: seatOf(env, body.name) }));
    case "queue":
      return pass(await call("queue", { ...who, seat: seatOf(env, body.name) }));
    case "decide":
      if (!isId(body.id) || !ACTIONS.includes(body.action as Action)) return fail(400, "invalid", { reason: "decision" });
      return pass(await call("decide", { ...who, seat: seatOf(env, body.name), id: body.id, action: body.action }));
    default: {
      const about = parseGame(body.about);
      if (!about) return fail(400, "invalid", { reason: "about" });
      if (!isName(body.name)) return fail(400, "invalid", { reason: "name" });
      if (typeof body.text !== "string" || typeof body.platinum !== "boolean") return fail(400, "invalid", { reason: "text" });
      if (body.to !== undefined && !isId(body.to)) return fail(400, "invalid", { reason: "to" });
      const text = cleanText(body.text);
      const refused = refusal(text);
      if (refused) return fail(422, "refused", { reason: refused });
      return pass(
        await call("write", { ...who, author: await authorCode(body.voter), name: body.name, about, platinum: body.platinum, text, to: body.to }),
      );
    }
  }
}

/** To the installs that turned notifications on: the others' watchers have nobody to tell. */
async function notify(env: Env, notices: Notice[]): Promise<void> {
  const watchers = env.WATCHERS;
  if (!watchers) return;
  await Promise.all(
    notices.map(async ({ device, ...notice }) => {
      try {
        await watchers.get(watchers.idFromString(device)).fetch("https://watcher/notice", {
          method: "POST",
          headers: { "content-type": "application/json" },
          body: JSON.stringify(notice),
        });
      } catch (error) {
        console.log(`comment notice failed: ${error instanceof Error ? error.name : "error"}`);
      }
    }),
  );
}

// MARK: - The desk

interface Who {
  writer: string;
  caller: string;
  device: string | null;
  /** The moderator's seat the person's name asks for. */
  seat?: string;
}

interface Row {
  id: number;
  work: number;
  root: number | null;
  target: number | null;
  writer: string;
  author: string;
  name: string;
  platinum: number;
  text: string;
  list: string;
  device: string | null;
  /** `withdrawn`: its author took it back after a report; the moderator still sees it. */
  state: "shown" | "hidden" | "withdrawn" | "removed";
  kept: number;
  at: number;
}

/** The game's id of our own, looked up or made (RatingsBook). */
export interface Works {
  find(list: string, name?: string, shape?: string): number | undefined;
  make(game: GameRef): number;
}

/** The comments' part of the book (RatingsBook): they stand on its games and its storage. */
export class CommentsDesk {
  constructor(
    private readonly storage: RatingsStorage,
    private readonly now: () => number,
    private readonly works: Works,
  ) {
    for (const statement of [
      // `root`: the comment a reply stands under; `target`: the one it answers. `kept`: a moderator has
      // looked and left it, more reports do not hide it.
      `CREATE TABLE IF NOT EXISTS comments (id INTEGER PRIMARY KEY AUTOINCREMENT, work INTEGER NOT NULL, root INTEGER, target INTEGER,
        writer TEXT NOT NULL, author TEXT NOT NULL, name TEXT NOT NULL, platinum INTEGER NOT NULL, text TEXT NOT NULL, list TEXT NOT NULL,
        caller TEXT NOT NULL, device TEXT, state TEXT NOT NULL DEFAULT 'shown', kept INTEGER NOT NULL DEFAULT 0, at INTEGER NOT NULL)`,
      "CREATE INDEX IF NOT EXISTS comments_work ON comments (work, root, id)",
      "CREATE INDEX IF NOT EXISTS comments_root ON comments (root, id)",
      "CREATE INDEX IF NOT EXISTS comments_writer ON comments (writer, at)",
      "CREATE INDEX IF NOT EXISTS comments_caller ON comments (caller, writer)",
      `CREATE TABLE IF NOT EXISTS reports (comment INTEGER NOT NULL, writer TEXT NOT NULL, caller TEXT NOT NULL, reason TEXT NOT NULL,
        at INTEGER NOT NULL, PRIMARY KEY (comment, writer))`,
      "CREATE INDEX IF NOT EXISTS reports_writer ON reports (writer, at)",
      "CREATE TABLE IF NOT EXISTS bans (writer TEXT PRIMARY KEY, at INTEGER NOT NULL)",
      "CREATE TABLE IF NOT EXISTS blocks (writer TEXT NOT NULL, author TEXT NOT NULL, PRIMARY KEY (writer, author))",
      "CREATE TABLE IF NOT EXISTS seats (seat TEXT PRIMARY KEY, caller TEXT NOT NULL, writer TEXT NOT NULL, device TEXT, at INTEGER NOT NULL)",
    ]) {
      storage.sql.exec(statement);
    }
  }

  private rows<T>(query: string, ...bindings: (string | number | null)[]): T[] {
    return this.storage.sql.exec(query, ...bindings).toArray() as T[];
  }

  private count(query: string, ...bindings: (string | number | null)[]): number {
    return this.rows<{ n: number }>(query, ...bindings)[0]?.n ?? 0;
  }

  answer(name: string, body: any): Response {
    switch (name) {
      case "list":
        return json(this.list(body.game, body.name, body.shape, body.before));
      case "write":
        return this.storage.transactionSync(() => this.write(body));
      case "erase":
        return this.storage.transactionSync(() => this.erase(body, body.id));
      case "report":
        return this.storage.transactionSync(() => this.report(body, body.id, body.reason, body.seats));
      case "unblock":
        this.storage.sql.exec("DELETE FROM blocks WHERE writer = ? AND author = ?", body.writer, body.author);
        return json({ ok: true });
      case "me":
        return this.me(body);
      case "queue":
        return this.sits(body) ? this.queue() : fail(403, "moderator");
      case "decide":
        return this.sits(body) ? this.storage.transactionSync(() => this.decide(body.id, body.action)) : fail(403, "moderator");
      default:
        return fail(404, "not_found");
    }
  }

  // MARK: Reading

  private list(game: string, name?: string, shape?: string, before?: number) {
    const work = this.works.find(game, name, shape);
    if (work === undefined) return { count: 0, comments: [], more: false };
    // One that is gone stays only as the place its answers stand under.
    const found = this.rows<Row>(
      `SELECT * FROM comments c WHERE work = ? AND root IS NULL AND id < ?
        AND (state = 'shown' OR EXISTS (SELECT 1 FROM comments r WHERE r.root = c.id AND r.state = 'shown'))
        ORDER BY id DESC LIMIT ?`,
      work, before ?? Number.MAX_SAFE_INTEGER, COMMENTS.page + 1,
    );
    const roots = found.slice(0, COMMENTS.page);
    return {
      count: this.count("SELECT COUNT(*) AS n FROM comments WHERE work = ? AND state = 'shown'", work),
      comments: roots.map((root) => ({
        ...this.told(root),
        replies: this.rows<Row>("SELECT * FROM comments WHERE root = ? AND state = 'shown' ORDER BY id LIMIT ?", root.id, COMMENTS.replies).map((reply) => this.told(reply)),
      })),
      more: found.length > COMMENTS.page,
    };
  }

  private told(row: Row): Comment {
    if (row.state !== "shown") return { id: row.id, at: row.at, removed: true };
    const to = row.target !== null && row.target !== row.root ? this.row(row.target) : undefined;
    return {
      id: row.id,
      at: row.at,
      author: row.author,
      name: row.name,
      platinum: row.platinum === 1,
      text: row.text,
      ...(to?.state === "shown" ? { to: to.name } : {}),
    };
  }

  private row(id: number): Row | undefined {
    return this.rows<Row>("SELECT * FROM comments WHERE id = ?", id)[0];
  }

  private gameName(work: number): string {
    return this.rows<{ name: string }>("SELECT name FROM works WHERE id = ?", work)[0]?.name ?? "";
  }

  // MARK: Writing

  private isBanned(writer: string): boolean {
    return this.count("SELECT COUNT(*) AS n FROM bans WHERE writer = ?", writer) > 0;
  }

  private write(asked: Who & { author: string; name: string; about: GameRef; platinum: boolean; text: string; to?: number }): Response {
    const { writer, caller, device, author, name, text } = asked;
    const now = this.now();
    if (this.isBanned(writer)) return fail(403, "banned");
    this.tidy();
    const target = asked.to === undefined ? undefined : this.row(asked.to);
    if (asked.to !== undefined && target?.state !== "shown") return fail(404, "gone");

    const work = target?.work ?? this.works.make(asked.about);
    const last = this.rows<Row>("SELECT * FROM comments WHERE writer = ? ORDER BY id DESC LIMIT 1", writer)[0];
    if (last && last.state === "shown" && last.work === work && last.target === (target?.id ?? null) && last.text === text && now - last.at < COMMENTS.repeat) {
      return json({ comment: this.told(last) });
    }
    if (last && now - last.at < COMMENTS.pause) return fail(429, "limit", { reason: "pause" });
    if (this.count("SELECT COUNT(*) AS n FROM comments WHERE writer = ? AND at > ?", writer, now - DAY) >= COMMENTS.perDay) return fail(429, "limit", { reason: "day" });
    if (caller !== "dev" && this.count("SELECT COUNT(DISTINCT writer) AS n FROM comments WHERE caller = ? AND writer != ?", caller, writer) >= COMMENTS.authorsPerKey) {
      return fail(429, "limit", { reason: "accounts" });
    }

    const root = target ? (target.root ?? target.id) : null;
    if (root !== null && this.count("SELECT COUNT(*) AS n FROM comments WHERE root = ? AND state = 'shown'", root) >= COMMENTS.replies) {
      return fail(429, "limit", { reason: "thread" });
    }
    const { id } = this.rows<{ id: number }>(
      `INSERT INTO comments (work, root, target, writer, author, name, platinum, text, list, caller, device, at)
        VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?) RETURNING id`,
      work, root, target?.id ?? null, writer, author, name, asked.platinum ? 1 : 0, text, asked.about.game, caller, device, now,
    )[0]!;
    // Sony lets an online id be changed, and a platinum comes after a question: the older ones follow.
    this.storage.sql.exec("UPDATE comments SET name = ?, device = COALESCE(?, device) WHERE writer = ? AND state != 'removed'", name, device, writer);
    if (asked.platinum) this.storage.sql.exec("UPDATE comments SET platinum = 1 WHERE writer = ? AND work = ?", writer, work);

    const notices: Notice[] =
      target?.device && target.writer !== writer && this.count("SELECT COUNT(*) AS n FROM blocks WHERE writer = ? AND author = ?", target.writer, author) === 0
        ? [{ device: target.device, writer: target.writer, kind: "reply", game: target.list, gameName: this.gameName(work), name, text }]
        : [];
    return json({ comment: this.told(this.row(id)!), notices });
  }

  /** The words and the name go at once; an empty row stays where answers stand under it. */
  private wipe(where: string, ...bindings: (string | number)[]): void {
    this.storage.sql.exec(`UPDATE comments SET state = 'removed', text = '', name = '', author = '', device = NULL WHERE ${where}`, ...bindings);
    this.storage.sql.exec("DELETE FROM reports WHERE comment IN (SELECT id FROM comments WHERE state = 'removed')");
    this.tidy();
  }

  /** What is gone counts in the writer's limits for a day; then the row goes too, or, with answers
   * under it, forgets whose it was. */
  private tidy(): void {
    const old = this.now() - DAY;
    this.storage.sql.exec("UPDATE comments SET state = 'removed', text = '', name = '', author = '', device = NULL WHERE state = 'withdrawn' AND at < ?", this.now() - COMMENTS.withdrawn);
    this.storage.sql.exec("DELETE FROM comments WHERE state = 'removed' AND at < ? AND NOT EXISTS (SELECT 1 FROM comments r WHERE r.root = comments.id)", old);
    this.storage.sql.exec("UPDATE comments SET writer = '', caller = '' WHERE state = 'removed' AND at < ? AND writer != ''", old);
  }

  private erase({ writer }: Who, id?: number): Response {
    // An insult taken back once it was reported still has its author to answer: gone for everyone but
    // the moderator.
    this.storage.sql.exec(
      `UPDATE comments SET state = 'withdrawn' WHERE writer = ? AND (? IS NULL OR id = ?) AND state != 'removed' AND kept = 0
        AND EXISTS (SELECT 1 FROM reports r WHERE r.comment = comments.id AND r.reason != 'block')`,
      writer, id ?? null, id ?? null,
    );
    if (id === undefined) this.wipe("writer = ? AND state != 'withdrawn'", writer);
    else this.wipe("writer = ? AND id = ? AND state != 'withdrawn'", writer, id);
    return json({ ok: true });
  }

  // MARK: Reports

  private report({ writer, caller }: Who, id: number, reason: Reason, seats: string[]): Response {
    const row = this.row(id);
    // Gone already, or one's own: nothing to report, and nothing to tell the app about it.
    if (!row || row.state === "removed" || row.writer === writer) return json({ ok: true });
    if (reason === "block") this.storage.sql.exec("INSERT OR IGNORE INTO blocks (writer, author) VALUES (?, ?)", writer, row.author);
    // Someone who may not write has no say in what others read.
    if (this.isBanned(writer)) return json({ ok: true });
    const now = this.now();
    if (this.count("SELECT COUNT(*) AS n FROM reports WHERE writer = ? AND at > ?", writer, now - DAY) >= COMMENTS.reportsPerDay) return fail(429, "limit", { reason: "day" });
    const isNew = this.count("SELECT COUNT(*) AS n FROM reports WHERE comment = ? AND writer = ?", id, writer) === 0;
    this.storage.sql.exec(
      `INSERT INTO reports (comment, writer, caller, reason, at) VALUES (?, ?, ?, ?, ?)
        ON CONFLICT (comment, writer) DO UPDATE SET reason = CASE WHEN excluded.reason = 'block' THEN reason ELSE excluded.reason END`,
      id, writer, caller, reason, now,
    );
    // Someone dislikes the author: told to the moderator, but no vote against the comment. Three
    // accounts of one phone are one person.
    const people = this.count("SELECT COUNT(DISTINCT CASE WHEN caller = 'dev' THEN writer ELSE caller END) AS n FROM reports WHERE comment = ? AND reason != 'block'", id);
    if (people >= COMMENTS.reportsToHide && row.kept === 0 && row.state === "shown") this.storage.sql.exec("UPDATE comments SET state = 'hidden' WHERE id = ?", id);
    const notices: Notice[] =
      isNew && row.kept === 0
        ? this.rows<{ seat: string; device: string; writer: string }>("SELECT seat, device, writer FROM seats WHERE device IS NOT NULL").filter(({ seat }) => seats.includes(seat)).map(({ device, writer }) => ({
            device, writer, kind: "report", game: row.list, gameName: this.gameName(row.work), name: row.name, text: row.text,
          }))
        : [];
    return json({ ok: true, notices });
  }

  // MARK: A moderator

  /** The seat is the first install's that came with its name: the owner takes it before a release. */
  private sits({ seat, caller, writer, device }: Who): boolean {
    if (!seat) return false;
    this.storage.sql.exec("INSERT OR IGNORE INTO seats (seat, caller, writer, device, at) VALUES (?, ?, ?, ?, ?)", seat, caller, writer, device, this.now());
    return this.count("SELECT COUNT(*) AS n FROM seats WHERE seat = ? AND caller = ? AND writer = ?", seat, caller, writer) > 0;
  }

  private waiting(limit: number): Row[] {
    return this.rows<Row>(
      `SELECT * FROM comments c WHERE kept = 0 AND state != 'removed' AND EXISTS (SELECT 1 FROM reports r WHERE r.comment = c.id)
        ORDER BY state != 'shown' DESC, id LIMIT ?`,
      limit,
    );
  }

  private me(who: Who): Response {
    const moderator = this.sits(who);
    return json({ banned: this.isBanned(who.writer), moderator, ...(moderator ? { waiting: this.waiting(COMMENTS.queue).length } : {}) });
  }

  private queue(): Response {
    const reports: Reported[] = this.waiting(COMMENTS.queue).map((row) => ({
      id: row.id,
      at: row.at,
      game: row.list,
      gameName: this.gameName(row.work),
      name: row.name,
      text: row.text,
      hidden: row.state !== "shown",
      reasons: Object.fromEntries(
        this.rows<{ reason: Reason; n: number }>("SELECT reason, COUNT(*) AS n FROM reports WHERE comment = ? GROUP BY reason", row.id).map(({ reason, n }) => [reason, n]),
      ),
    }));
    return json({ reports });
  }

  private decide(id: number, action: Action): Response {
    const row = this.row(id);
    if (!row || row.state === "removed") return fail(404, "gone");
    if (action === "keep") {
      // Its author has taken it back: fine or not, it goes.
      if (row.state === "withdrawn") this.wipe("id = ?", id);
      else this.storage.sql.exec("UPDATE comments SET state = 'shown', kept = 1 WHERE id = ?", id);
    }
    if (action === "remove") this.wipe("id = ?", id);
    if (action === "ban") {
      this.storage.sql.exec("INSERT OR IGNORE INTO bans (writer, at) VALUES (?, ?)", row.writer, this.now());
      this.wipe("writer = ?", row.writer);
    }
    return json({ ok: true });
  }
}
