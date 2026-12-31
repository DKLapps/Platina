import { beforeEach, describe, expect, it } from "vitest";
import { commentAlert } from "../src/alerts-text";
import { authorCode, COMMENTS, writerSeal } from "../src/comments";
import worker from "../src/index";
import { RatingsBook } from "../src/ratings";
import { MemoryKV, sqlStorage } from "./helpers";

// The players' comments (docs/assistant.md §12): one level of replies, limits, the filter, reports and
// the moderator, and what the others may see of an author. The book runs on node's own SQLite.

const voter = (n: number) => n.toString(16).padStart(64, "0");
const PS5 = "NPWR10001_00";
const PS4 = "NPWR10002_00";
const about = (extra: object = {}) => ({ game: PS5, name: "Emberfall", shape: "30-12-4", ...extra });

function setUp() {
  const clock = { now: 1_800_000_000_000 };
  const store = sqlStorage();
  const book = new RatingsBook({ storage: store }, undefined, () => clock.now);
  const pushes: { device: string; notice: any }[] = [];
  const env = {
    ATTEST: new MemoryKV(), QUOTA: new MemoryKV(), GUIDES: new MemoryKV(), TOKEN_KEY: "a key", DEV_TOKEN: "secret", ASSISTANT_ENABLED: "false", MODERATORS: "Boss_1, other",
    RATINGS: { idFromName: (name: string) => name, get: () => ({ fetch: (url: string, init: RequestInit) => book.fetch(new Request(url, init)) }) },
    WATCHERS: {
      idFromName: (name: string) => ({ toString: () => `watcher of ${name}` }),
      idFromString: (id: string) => id,
      get: (device: string) => ({
        fetch: async (_: string, init: RequestInit) => {
          pushes.push({ device, notice: JSON.parse(init.body as string) });
          return new Response("{}");
        },
      }),
    },
  };
  const waiting: Promise<unknown>[] = [];
  const ask = async (method: string, path: string, body?: unknown, headers: Record<string, string> = { "x-platina-dev": "secret" }) => {
    const request = new Request(`https://plati.example${path}`, { method, headers, body: body === undefined ? undefined : JSON.stringify(body) });
    const response = await worker.fetch(request, env as never, { waitUntil: (p: Promise<unknown>) => waiting.push(p) } as never);
    await Promise.all(waiting.splice(0));
    return { status: response.status, body: (await response.json()) as any };
  };
  /** Player `n` writes, long enough after the last one. */
  const write = async (n: number, text: string, extra: object = {}) => {
    clock.now += COMMENTS.pause;
    return ask("POST", "/v1/comments", { voter: voter(n), name: `player_${n}`, about: about(), platinum: false, text, ...extra });
  };
  const list = async (query = `game=${PS5}`) => (await ask("GET", `/v1/comments?${query}`, undefined, {})).body;
  const report = (n: number, id: number, reason = "abuse") => ask("POST", "/v1/comments/report", { voter: voter(n), id, reason });
  const boss = (path: string, extra: object = {}) => ask("POST", `/v1/comments/${path}`, { voter: voter(900), name: "boss_1", ...extra });
  return { clock, store, env, pushes, ask, write, list, report, boss };
}

let t: ReturnType<typeof setUp>;
beforeEach(() => {
  t = setUp();
});

describe("a thread", () => {
  it("shows comments the newest first, with their replies the oldest first", async () => {
    const first = (await t.write(1, "Глава 6 закрывает задания")).body.comment;
    await t.write(2, "Спасибо!", { to: first.id });
    const third = (await t.write(3, "А дальше?", { to: first.id })).body.comment;
    await t.write(1, "Дальше свободно", { to: third.id });
    await t.write(2, "41 час", { platinum: true });
    const { count, comments, more } = await t.list();
    expect(count).toBe(5);
    expect(more).toBe(false);
    expect(comments.map((c: any) => c.text)).toEqual(["41 час", "Глава 6 закрывает задания"]);
    expect(comments[1].replies.map((c: any) => [c.name, c.text, c.to])).toEqual([["player_2", "Спасибо!", undefined], ["player_3", "А дальше?", undefined], ["player_1", "Дальше свободно", "player_3"]]);
    // The platinum told with a later comment stands by the earlier one too.
    expect(comments[1].replies[0].platinum).toBe(true);
    expect(comments[1].platinum).toBe(false);
  });

  it("is one for the game's PS4 and PS5 lists, and with the votes", async () => {
    await t.write(1, "PS5");
    await t.write(2, "PS4", { about: about({ game: PS4, name: "EMBERFALL™" }) });
    expect((await t.list(`game=${PS4}`)).comments.map((c: any) => c.text)).toEqual(["PS4", "PS5"]);
    // A list nobody has written from finds the thread by the game's name and trophies.
    const other = "game=NPWR10009_00";
    expect((await t.list(other)).count).toBe(0);
    expect((await t.list(`${other}&name=Emberfall&shape=30-12-4`)).count).toBe(2);
    expect((await t.list(`${other}&name=Emberfall&shape=9-2-1`)).count).toBe(0);
    // Met under two names, then tied by a vote.
    await t.write(3, "Третий", { about: { game: "NPWR10003_00", name: "Пепел", shape: "30-12-4" } });
    expect((await t.list()).count).toBe(2);
    await t.ask("POST", "/v1/ratings", { voter: voter(4), votes: [{ ...about({ name: "Пепел" }), difficulty: 3 }] });
    expect((await t.list()).count).toBe(3);
  });

  it("comes by pages", async () => {
    for (let i = 0; i < COMMENTS.page + 3; i++) await t.write(i + 1, `Комментарий ${i}`);
    const first = await t.list();
    expect(first.comments).toHaveLength(COMMENTS.page);
    expect(first.more).toBe(true);
    const next = await t.list(`game=${PS5}&before=${first.comments.at(-1).id}`);
    expect(next.comments.map((c: any) => c.text)).toEqual(["Комментарий 2", "Комментарий 1", "Комментарий 0"]);
    expect(next.more).toBe(false);
  });

  it("is empty for a game nobody has written of", async () => {
    expect(await t.list("game=NPWR99999_00")).toEqual({ count: 0, comments: [], more: false });
    expect((await t.ask("GET", "/v1/comments?game=x")).status).toBe(400);
  });
});

describe("the writer", () => {
  it("is known to the others by a code the app can make, never by the account's", async () => {
    const { comment } = (await t.write(1, "Привет")).body;
    expect(comment.author).toBe(await authorCode(voter(1)));
    expect(JSON.stringify(await t.list())).not.toContain(voter(1));
    await t.ask("POST", "/v1/ratings", { voter: voter(1), votes: [{ ...about(), difficulty: 3 }] });
    const row = t.store.sql.exec("SELECT writer FROM comments").toArray()[0]!;
    // The table does not tie a name to its votes.
    expect(t.store.sql.exec("SELECT voter FROM votes").toArray()[0]!.voter).not.toBe(row.writer);
    expect(row.writer).not.toBe(voter(1));
  });

  it("has the new name on the old comments", async () => {
    await t.write(1, "Раз");
    await t.write(1, "Два", { name: "new-name" });
    expect((await t.list()).comments.map((c: any) => c.name)).toEqual(["new-name", "new-name"]);
  });

  it("takes back one comment, or all; the answers of others stay", async () => {
    const { comment } = (await t.write(1, "Раз")).body;
    await t.write(2, "Ответ", { to: comment.id });
    await t.write(1, "Два");
    // Not somebody else's.
    await t.ask("DELETE", "/v1/comments", { voter: voter(3), id: comment.id });
    expect((await t.list()).count).toBe(3);
    await t.ask("DELETE", "/v1/comments", { voter: voter(1) });
    const { count, comments } = await t.list();
    expect(count).toBe(1);
    expect(comments).toEqual([{ id: comment.id, at: comment.at, removed: true, replies: [expect.objectContaining({ text: "Ответ" })] }]);
    // The day's limits past, nothing says whose it was.
    t.clock.now += 25 * 3_600_000;
    await t.write(5, "Позже");
    expect(t.store.sql.exec("SELECT writer, text, name FROM comments WHERE state = 'removed'").toArray()).toEqual([{ writer: "", text: "", name: "" }]);
  });

  it("cannot answer without end under one comment", async () => {
    const { comment } = (await t.write(1, "Ветка")).body;
    for (let i = 0; i < COMMENTS.replies; i++) expect((await t.write(i + 2, `Ответ ${i}`, { to: comment.id })).status).toBe(200);
    expect((await t.write(999, "Ещё", { to: comment.id })).body).toEqual({ error: "limit", reason: "thread" });
    expect((await t.list()).comments[0].replies).toHaveLength(COMMENTS.replies);
  });

  it("cannot flood", async () => {
    const send = (text: string) => t.ask("POST", "/v1/comments", { voter: voter(1), name: "player_1", about: about(), platinum: false, text });
    const { body } = await send("Раз");
    // The same again is the app asking twice.
    expect((await send("Раз")).body.comment.id).toBe(body.comment.id);
    expect(await send("Два")).toEqual({ status: 429, body: { error: "limit", reason: "pause" } });
    for (let i = 1; i < COMMENTS.perDay; i++) expect((await t.write(1, `№ ${i}`)).status).toBe(200);
    // Deleting does not give the day back.
    await t.ask("DELETE", "/v1/comments", { voter: voter(1) });
    expect((await t.write(1, "Ещё")).body).toEqual({ error: "limit", reason: "day" });
  });

  it("is refused with words, links and nothing at all, told why", async () => {
    for (const [text, reason] of [["иди нахуй", "words"], ["t.me/abc", "link"], [" \n ", "empty"], ["a".repeat(501), "long"]]) {
      expect(await t.write(1, text!)).toEqual({ status: 422, body: { error: "refused", reason } });
    }
    expect((await t.list()).count).toBe(0);
    for (const bad of [{ name: "no spaces" }, { platinum: "yes" }, { about: { game: "x", name: "y" } }, { to: -1 }, { voter: "x" }]) {
      expect((await t.write(1, "ok", bad)).status).toBe(400);
    }
  });

  it("has to be the app", async () => {
    const body = { voter: voter(1), name: "player_1", about: about(), platinum: false, text: "ok" };
    expect((await t.ask("POST", "/v1/comments", body, {})).status).toBe(401);
    expect((await t.ask("POST", "/v1/comments/report", { voter: voter(1), id: 1, reason: "spam" }, {})).status).toBe(401);
    expect((await t.ask("DELETE", "/v1/comments", { voter: voter(1) }, {})).status).toBe(401);
  });
});

describe("a push", () => {
  it("goes to whom was answered, not to oneself", async () => {
    const { comment } = (await t.write(1, "Как пройти главу 6?")).body;
    await t.write(1, "Сам понял", { to: comment.id });
    expect(t.pushes).toEqual([]);
    const answer = await t.write(2, "Через ворота", { to: comment.id });
    expect(answer.body).toEqual({ comment: expect.objectContaining({ text: "Через ворота" }) });
    expect(t.pushes).toEqual([{ device: "watcher of dev", notice: { writer: await writerSeal("a key", voter(1)), kind: "reply", game: PS5, gameName: "Emberfall", name: "player_2", text: "Через ворота" } }]);
  });

  it("does not come from someone the person blocked, until unblocked", async () => {
    const { comment } = (await t.write(1, "Как пройти главу 6?")).body;
    const rude = (await t.write(2, "Никак", { to: comment.id })).body.comment;
    await t.report(1, rude.id, "block");
    await t.write(2, "Совсем никак", { to: comment.id });
    expect(t.pushes).toHaveLength(1);
    await t.ask("POST", "/v1/comments/unblock", { voter: voter(1), author: await authorCode(voter(2)) });
    await t.write(2, "Ладно, через ворота", { to: comment.id });
    expect(t.pushes).toHaveLength(2);
  });

  it("says who and what, in the person's language", () => {
    const notice = { writer: "w", kind: "reply" as const, game: PS5, gameName: "Emberfall", name: "player_2", text: `Через\nворота ${"а".repeat(200)}` };
    const alert = commentAlert("ru", notice);
    expect(alert.title).toBe("Ответ от player_2 · Emberfall");
    expect([...alert.body]).toHaveLength(140);
    expect(alert.data).toEqual({ gameId: PS5, comments: "reply" });
    expect(commentAlert("en", { ...notice, kind: "report", text: "ok" })).toMatchObject({ title: "Reported comment · Emberfall", body: "player_2: ok" });
  });
});

describe("reports", () => {
  it("hide a comment after two people's, until the moderator puts it back for good", async () => {
    const { comment } = (await t.write(1, "Спорное")).body;
    await t.report(2, comment.id);
    await t.report(2, comment.id, "spam");
    // A block is a dislike, one's own is nothing.
    await t.report(3, comment.id, "block");
    await t.report(1, comment.id);
    expect((await t.list()).count).toBe(1);
    await t.report(4, comment.id);
    expect(await t.list()).toMatchObject({ count: 0, comments: [] });

    const { reports } = (await t.boss("queue")).body;
    expect(reports).toEqual([{ id: comment.id, at: comment.at, game: PS5, gameName: "Emberfall", name: "player_1", text: "Спорное", hidden: true, reasons: { abuse: 1, spam: 1, block: 1 } }]);
    await t.boss("decide", { id: comment.id, action: "keep" });
    expect((await t.list()).count).toBe(1);
    expect((await t.boss("queue")).body.reports).toEqual([]);
    await t.report(5, comment.id);
    await t.report(6, comment.id);
    expect((await t.list()).count).toBe(1);
  });

  it("reach the moderator's phone, once a person", async () => {
    const { comment } = (await t.write(1, "Спорное")).body;
    await t.report(2, comment.id);
    expect(t.pushes).toEqual([]);
    expect((await t.boss("me")).body).toEqual({ banned: false, moderator: true, waiting: 1 });
    await t.report(2, comment.id, "spam");
    await t.report(3, comment.id);
    expect(t.pushes.map((push) => push.notice.kind)).toEqual(["report"]);
  });

  it("let the moderator remove one, or ban its author with all they wrote", async () => {
    const { comment } = (await t.write(1, "Раз")).body;
    await t.write(1, "Два");
    await t.write(2, "Чужой");
    await t.boss("decide", { id: comment.id, action: "remove" });
    expect((await t.list()).count).toBe(2);
    const [, second] = (await t.list()).comments;
    await t.boss("decide", { id: second.id, action: "ban" });
    expect((await t.list()).comments.map((c: any) => c.text)).toEqual(["Чужой"]);
    expect(await t.write(1, "Я вернулся")).toEqual({ status: 403, body: { error: "banned" } });
    expect((await t.ask("POST", "/v1/comments/me", { voter: voter(1), name: "player_1" })).body).toEqual({ banned: true, moderator: false });
  });

  it("of a banned person count for nothing", async () => {
    const { comment } = (await t.write(1, "Обычный")).body;
    for (const n of [2, 3]) {
      const { comment: theirs } = (await t.write(n, "Чужой")).body;
      await t.boss("decide", { id: theirs.id, action: "ban" });
      await t.report(n, comment.id);
    }
    expect((await t.list()).comments.map((c: any) => c.text)).toEqual(["Обычный"]);
    expect((await t.boss("queue")).body.reports).toEqual([]);
  });

  it("outlive the comment: taken back, it still waits for the moderator", async () => {
    const { comment } = (await t.write(1, "Грубость")).body;
    await t.report(2, comment.id);
    await t.ask("DELETE", "/v1/comments", { voter: voter(1), id: comment.id });
    expect((await t.list()).count).toBe(0);
    expect((await t.boss("queue")).body.reports).toMatchObject([{ text: "Грубость", hidden: true }]);
    await t.boss("decide", { id: comment.id, action: "ban" });
    expect((await t.write(1, "Снова я")).status).toBe(403);
    expect((await t.boss("decide", { id: comment.id, action: "ban" })).status).toBe(404);
    // Nobody decided for a week: the words go anyway.
    const second = (await t.write(4, "Тоже грубость")).body.comment;
    await t.report(2, second.id);
    await t.ask("DELETE", "/v1/comments", { voter: voter(4) });
    t.clock.now += COMMENTS.withdrawn + 1;
    await t.write(5, "Позже");
    expect(JSON.stringify(t.store.sql.exec("SELECT text FROM comments").toArray())).not.toContain("грубость");
  });

  it("are decided by the first who came with the moderator's name, not by whoever says it later", async () => {
    expect((await t.boss("me")).body.moderator).toBe(true);
    expect((await t.boss("me", { voter: voter(901) })).body.moderator).toBe(false);
    expect((await t.boss("queue", { voter: voter(901) })).status).toBe(403);
    // A new phone: the secret gives the seat anew, and the old one is out.
    t.env.MODERATORS = "Boss_1:2";
    expect((await t.boss("me", { voter: voter(901) })).body.moderator).toBe(true);
    expect((await t.boss("queue")).status).toBe(403);
  });

  it("are the moderator's alone", async () => {
    const { comment } = (await t.write(1, "Раз")).body;
    for (const path of ["queue", "decide"]) {
      expect((await t.ask("POST", `/v1/comments/${path}`, { voter: voter(2), name: "player_2", id: comment.id, action: "ban" })).status).toBe(403);
    }
    await t.boss("me");
    t.env.MODERATORS = "";
    expect((await t.boss("queue")).status).toBe(403);
    expect((await t.boss("queue", { name: "" })).status).toBe(403);
    // Nor do the pushes go on once the name has left the secret.
    await t.report(3, comment.id);
    expect(t.pushes).toEqual([]);
  });
});
