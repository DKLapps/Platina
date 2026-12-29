import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import { SAVE_GUIDE } from "../src/guide";
import { SAVE_CHAPTER, SAVE_WALKTHROUGH } from "../src/walkthrough";
import { eventsOf, MemoryKV, message, parseSSE, toolUse } from "./helpers";
import { invoke, MemoryNamespace, pass } from "./runtime";

// Builds that outlive the app that asked (docs/assistant.md §4a), against a slow fake model and
// Cloudflare's rules (runtime.ts).
const model = vi.hoisted(() => ({ calls: [] as { tools: { name: string }[] }[], ms: 60_000, fail: undefined as undefined | "before" | "during" }));

vi.mock("@anthropic-ai/sdk", async (importOriginal) => {
  const actual = await importOriginal<typeof import("@anthropic-ai/sdk")>();
  const Real = actual.default;
  const wait = (ms: number, signal?: AbortSignal) =>
    new Promise<void>((resolve, reject) => {
      setTimeout(resolve, ms);
      signal?.addEventListener("abort", () => reject(new Real.APIUserAbortError()));
    });
  class SlowAnthropic extends Real {
    constructor(options: ConstructorParameters<typeof Real>[0]) {
      super(options);
      Object.defineProperty(this, "beta", {
        value: {
          messages: {
            stream: (params: (typeof model.calls)[number], options?: { signal?: AbortSignal }) => {
              model.calls.push(params);
              const { fail, ms } = model;
              const answer = answerTo(params);
              return {
                abort() {},
                async *[Symbol.asyncIterator]() {
                  if (fail === "before") throw new Real.APIConnectionError({ message: "down" });
                  const [first, ...rest] = eventsOf(answer);
                  yield first;
                  await wait(ms, options?.signal);
                  if (fail === "during") throw new Real.APIConnectionError({ message: "down" });
                  yield* rest;
                },
                finalMessage: async () => answer,
              };
            },
          },
        },
      });
    }
  }
  return { ...actual, default: SlowAnthropic };
});

const guide = {
  summary: { difficulty: 4, hoursMin: 10, hoursMax: 15, playthroughs: 1, onlineTrophies: 0, missableTrophies: 0, glitchedTrophies: 0, difficultyAffects: false, overview: "Лёгкая платина." },
  steps: [{ title: "Шаг 1. Сюжет", text: "Пройди сюжет.", trophyIds: [1] }],
  missable: [],
  tips: [],
  sources: [],
};
const plan = {
  overview: "Один проход.",
  playthroughs: 1,
  chapters: [{ id: "c1", title: "Пролог", summary: "Деревня.", missable: [], choices: [], collectibles: [], trophyIds: [1], completionTrophyId: 1, playthrough: 1, sourceIds: [] }],
  cleanup: "",
  sources: [],
};
const steps = { steps: [{ kind: "path", text: "Иди налево.", trophyIds: [], spoiler: false, collectible: null, sourceId: null, imageUrl: null, video: null }], sources: [] };

function answerTo(params: { tools: { name: string }[] }) {
  const has = (name: string) => params.tools.some((tool) => tool.name === name);
  if (has(SAVE_GUIDE)) return message([toolUse("t1", SAVE_GUIDE, guide)], "tool_use");
  if (has(SAVE_WALKTHROUGH)) return message([toolUse("t1", SAVE_WALKTHROUGH, plan)], "tool_use");
  if (has(SAVE_CHAPTER)) return message([toolUse("t1", SAVE_CHAPTER, steps)], "tool_use");
  return message([], "end_turn");
}
const builds = () => model.calls.filter((c) => c.tools.some((t) => [SAVE_GUIDE, SAVE_WALKTHROUGH, SAVE_CHAPTER].includes(t.name))).length;

const index = await import("../src/index");
const worker = index.default;
const GAME_ID = "NPWR12345_00";
const DAY = "2026-12-29";

/** The server: the Worker, its KV, its builders. */
function server(vars: Record<string, string> = {}) {
  const kv = { attest: new MemoryKV(), quota: new MemoryKV(), guides: new MemoryKV() };
  // Absent before the fix: the Worker built by itself.
  const type = (index as Record<string, unknown>).GuideBuilder;
  const namespace = type ? new MemoryNamespace(type as never) : undefined;
  const env = { ATTEST: kv.attest, QUOTA: kv.quota, GUIDES: kv.guides, BUILDS: namespace, ANTHROPIC_API_KEY: "test", DEV_TOKEN: "dev", GUIDE_MAX_SEARCHES: "0", ...vars };
  if (namespace) namespace.env = env;
  const ask = (path = "/v1/guide", extra: Record<string, unknown> = {}, headers: Record<string, string> = { "x-platina-dev": "dev" }) =>
    invoke(
      worker,
      new Request(`https://assistant.example${path}`, {
        method: "POST",
        headers,
        body: JSON.stringify({
          protocol: 1,
          language: "ru",
          refresh: false,
          game: {
            npCommunicationId: GAME_ID,
            name: "Test Game",
            platform: "PS5",
            trophies: [
              { id: 0, name: "Платина", detail: "Все трофеи.", type: "platinum", hidden: false, groupId: "default" },
              { id: 1, name: "Прибытие", detail: "Пройти пролог.", type: "bronze", hidden: false, groupId: "default" },
            ],
          },
          ...extra,
        }),
      }),
      env,
    );
  const get = async (path: string) => (await worker.fetch(new Request(`https://assistant.example${path}?language=ru`), env as never, {} as never)).status;
  return { kv, env, namespace: namespace!, ask, get, count: () => kv.quota.store.get(`guides:dev:${DAY}`) ?? "0", spent: () => kv.quota.store.get(`calls:all:${DAY}`) ?? "0" };
}
const names = (text: string) => parseSSE(text).map((e) => e.event).filter(Boolean);

beforeEach(() => {
  vi.useFakeTimers({ now: new Date(`${DAY}T10:00:00Z`) });
  vi.stubGlobal("fetch", async () => new Response("", { status: 404 }));
  vi.spyOn(console, "log").mockImplementation(() => undefined);
  model.calls = [];
  model.ms = 60_000;
  model.fail = undefined;
});
afterEach(() => {
  vi.useRealTimers();
  vi.unstubAllGlobals();
  vi.restoreAllMocks();
});

describe("a build", () => {
  it("answers an app that stays: its steps, then the guide", async () => {
    const s = server();
    const app = s.ask();
    await app.response;
    await pass(61_000);
    expect(names(await app.body())).toEqual(["progress", "progress", "guide"]);
    expect(await s.get(`/v1/guide/${GAME_ID}`)).toBe(200);
    expect(s.count()).toBe("1");
    expect(s.spent()).toBe("50");
  });
});

describe("a build whose app has left", () => {
  const cases = [
    { path: "/v1/guide", cached: `/v1/guide/${GAME_ID}`, event: "guide", extra: {} },
    { path: "/v1/walkthrough", cached: `/v1/walkthrough/${GAME_ID}`, event: "walkthrough", extra: {} },
    { path: "/v1/walkthrough/chapter", cached: `/v1/walkthrough/${GAME_ID}/chapter/c1`, event: "chapter", extra: { chapterId: "c1" } },
  ];
  it.each(cases)("goes to its end and is kept: $path", async ({ path, cached, event, extra }) => {
    const s = server();
    if (event === "chapter") s.kv.guides.store.set(`walk:${GAME_ID}:ru`, JSON.stringify({ gameId: GAME_ID, language: "ru", generatedAt: "2026-12-28T10:00:00Z", ...plan }));
    const app = s.ask(path, extra);
    await app.response;
    await pass(5_000);
    await app.leave();
    await pass(90_000);
    expect(await s.get(cached)).toBe(200);
    expect(builds()).toBe(1);

    // Back in the app: the same request is answered from the cache.
    const back = s.ask(path, extra);
    await pass(100);
    expect(names(await back.body())).toEqual([event]);
    expect(builds()).toBe(1);
    expect(s.count()).toBe("1");
  });
});

/** An app that asked and is being answered. */
async function open(s: ReturnType<typeof server>, ...args: Parameters<ReturnType<typeof server>["ask"]>) {
  const app = s.ask(...args);
  await app.response;
  await pass(1_000);
  return app;
}
const KEY = `${GAME_ID}:ru`;
const DEV = { "x-platina-dev": "dev" };

describe("one guide, one build", () => {
  it("lets an app that came back half way listen to the build it left", async () => {
    const s = server();
    const app = await open(s);
    await pass(5_000);
    await app.leave();
    await pass(35_000);
    const back = await open(s);
    // The step it is at, at once: the screen does not start from nothing.
    expect(names(back.soFar())).toEqual(["progress"]);
    await pass(30_000);
    expect(names(await back.body())).toEqual(["progress", "progress", "guide"]);
    expect([builds(), s.count(), s.spent()]).toEqual([1, "1", "50"]);
  });

  it("builds once for two that ask at the same moment, and counts it once", async () => {
    const s = server();
    const both = [s.ask(), s.ask()];
    await Promise.all(both.map((app) => app.response));
    await pass(62_000);
    const [one, two] = await Promise.all(both.map((app) => app.body()));
    expect(parseSSE(one!).at(-1)).toEqual(parseSSE(two!).at(-1));
    expect(parseSSE(one!).at(-1)!.event).toBe("guide");
    expect([builds(), s.count(), s.spent()]).toEqual([1, "1", "50"]);
  });

  it("builds two languages, and two chapters, apart", async () => {
    const s = server();
    await open(s);
    await open(s, "/v1/guide", { language: "en" });
    await pass(61_000);
    expect(builds()).toBe(2);
    expect(s.namespace.calls).toEqual([KEY, `${GAME_ID}:en`]);
  });

  it("answers what was just built while KV does not show it yet, then keeps nothing", async () => {
    const s = server();
    const app = await open(s);
    await pass(61_000);
    await app.body();
    s.kv.guides.store.delete(KEY);
    const again = await open(s);
    expect(names(await again.body())).toEqual(["guide"]);
    expect(builds()).toBe(1);
    await pass(10 * 60_000);
    expect(s.namespace.objects.get(KEY)!.storage.store.size).toBe(0);
  });

  it("gives a rebuild to whoever left before it was ready, and builds anew when asked again", async () => {
    const s = server();
    s.kv.guides.store.set(KEY, JSON.stringify({ old: true }));
    const app = await open(s, "/v1/guide", { refresh: true });
    await app.leave();
    await pass(90_000);
    const back = await open(s, "/v1/guide", { refresh: true });
    expect(names(await back.body())).toEqual(["guide"]);
    expect(builds()).toBe(1);
    await open(s, "/v1/guide", { refresh: true });
    expect(builds()).toBe(2);
    expect(s.count()).toBe("2");
  });
});

describe("a build that fails", () => {
  it("is given back when the model never started, and can be asked for again", async () => {
    const s = server();
    model.fail = "before";
    const app = await open(s);
    expect(parseSSE(await app.body()).at(-1)).toEqual({ event: "error", data: { code: "upstream_unavailable", retryable: true } });
    expect([s.count(), s.spent()]).toEqual(["0", "0"]);
    model.fail = undefined;
    const again = await open(s);
    await pass(61_000);
    expect(names(await again.body()).at(-1)).toBe("guide");
    expect(s.count()).toBe("1");
  });

  it("is released when it broke half way with the app gone", async () => {
    const s = server();
    model.fail = "during";
    const app = await open(s);
    await app.leave();
    await pass(61_000);
    expect(s.namespace.objects.get(KEY)!.storage.store.size).toBe(0);
    model.fail = undefined;
    const again = await open(s);
    await pass(61_000);
    expect(names(await again.body()).at(-1)).toBe("guide");
    expect(builds()).toBe(2);
  });

  it("is released when the model never ends", async () => {
    const s = server();
    model.ms = 60 * 60_000;
    const app = await open(s);
    await pass(13 * 60_000);
    expect(parseSSE(await app.body()).at(-1)).toEqual({ event: "error", data: { code: "upstream_unavailable", retryable: true } });
    model.ms = 1_000;
    const again = await open(s);
    await pass(2_000);
    expect(names(await again.body()).at(-1)).toBe("guide");
  });
});

describe("a builder that restarts", () => {
  it("starts the build again, once, and counts it once", async () => {
    const s = server();
    await open(s);
    await pass(20_000);
    await s.namespace.restart(KEY);
    await pass(1_000);
    const back = await open(s);
    await pass(61_000);
    expect(names(await back.body()).at(-1)).toBe("guide");
    expect([builds(), s.count()]).toEqual([2, "1"]);
  });

  it("gives up after the second restart, and the next request builds", async () => {
    const s = server();
    await open(s);
    for (let i = 0; i < 2; i++) {
      await pass(20_000);
      await s.namespace.restart(KEY);
    }
    await pass(1_000);
    expect(s.namespace.objects.get(KEY)!.storage.store.size).toBe(0);
    await open(s);
    await pass(61_000);
    expect(await s.get(`/v1/guide/${GAME_ID}`)).toBe(200);
  });
});

describe("who may build", () => {
  it("keeps strangers out: no attestation, no builder", async () => {
    const s = server();
    for (const headers of [{}, { "x-platina-dev": "wrong" }, { "x-platina-key": btoa("x".repeat(32)), "x-platina-assertion": "AAAA" }]) {
      const app = s.ask("/v1/guide", {}, headers as Record<string, string>);
      expect((await app.response).status).toBe(401);
    }
    expect(s.namespace.calls).toEqual([]);
    expect(model.calls).toEqual([]);
  });

  it("shows a build under way to nobody by GET", async () => {
    const s = server();
    await open(s);
    expect(await s.get(`/v1/guide/${GAME_ID}`)).toBe(404);
  });

  it("stores the game and nothing of who asked", async () => {
    const s = server();
    const builder = s.namespace.get(KEY);
    const body = { language: "ru", refresh: false, game: { npCommunicationId: GAME_ID, name: "Test Game", platform: "PS5", trophies: [{ id: 1, name: "Прибытие", detail: "", type: "bronze", hidden: false, groupId: "default" }] } };
    const ask = (caller: string, tier: string) => builder.fetch("https://builder/", { method: "POST", body: JSON.stringify({ kind: "guide", body, caller, tier }) });
    void (await ask("key:SECRET-A", "pro")).body!.getReader();
    await pass(1_000);
    const stored = () => JSON.stringify([...s.namespace.objects.get(KEY)!.storage.store]);
    expect(stored()).toContain("Test Game");
    expect(stored()).not.toContain("SECRET");

    // Another install listens to the same build: nothing is taken from its limits, the free ones
    // included.
    expect((await ask("key:SECRET-B", "free")).status).toBe(200);
    expect([...s.kv.quota.store.keys()].filter((k) => k.includes("SECRET-B"))).toEqual([]);
    await pass(61_000);
    expect(builds()).toBe(1);
    expect(stored()).toContain("Лёгкая платина");
    expect(stored()).not.toContain("SECRET");
  });

  it("holds the limits: the free tier's games and the day's builds", async () => {
    const s = server({ FREE_GAMES: "0", DAILY_GUIDES: "1" });
    const body = { language: "ru", refresh: false, game: { npCommunicationId: GAME_ID, name: "Test Game", platform: "PS5", trophies: [] } };
    const answer = await s.namespace.get(KEY).fetch("https://builder/", { method: "POST", body: JSON.stringify({ kind: "guide", body, caller: "key:A", tier: "free" }) });
    expect([answer.status, await answer.json()]).toEqual([402, { error: "pro", reason: "games", limit: 0 }]);

    await open(s);
    const second = await s.ask("/v1/guide", { language: "en" }).response;
    expect(second.status).toBe(429);
    expect(builds()).toBe(1);
  });

  it("is not held up by an app that stopped reading", async () => {
    const s = server();
    const frozen = await worker.fetch(
      new Request("https://assistant.example/v1/guide", { method: "POST", headers: DEV, body: JSON.stringify({ protocol: 1, language: "ru", refresh: false, game: { npCommunicationId: GAME_ID, name: "Test Game", platform: "PS5", trophies: [{ id: 1, name: "A", detail: "", type: "bronze", hidden: false, groupId: "default" }] } }) }),
      s.env as never,
      {} as never,
    );
    expect(frozen.status).toBe(200);
    await pass(62_000);
    expect(await s.get(`/v1/guide/${GAME_ID}`)).toBe(200);
    // And the next one is not kept waiting behind it.
    const next = await open(s, "/v1/guide", { refresh: true });
    expect(names(await next.body())).toEqual(["guide"]);
  });
});
