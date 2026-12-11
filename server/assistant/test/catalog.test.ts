import { afterEach, describe, expect, it, vi } from "vitest";
import { lookupCatalogGame, parseCatalogQuery } from "../src/catalog";
import { baseGameName, findStrategeGameByName, primaryGameId } from "../src/stratege";
import { fixture, MemoryKV } from "./helpers";

// A store game nobody has played: its Stratege page by name, without a model (docs/assistant.md §10).

const COTL_URL = "https://stratege.ru/ps5/games/cult_of_the_lamb/trophies/spisok";
const cotlHtml = fixture("stratege-cult-of-the-lamb.html");

/** A fetch that serves `pages` by URL (404 otherwise) and records what was asked. */
function site(pages: Record<string, string>) {
  const asked: string[] = [];
  const fetcher = (async (input: RequestInfo | URL) => {
    const url = String(input);
    asked.push(url);
    const page = pages[url];
    return page ? new Response(page, { status: 200 }) : new Response("not found", { status: 404 });
  }) as typeof fetch;
  return { fetcher, asked };
}

describe("a store game's name", () => {
  it("loses its edition", () => {
    expect(baseGameName("Cult of the Lamb: Cultist Edition")).toBe("Cult of the Lamb");
    expect(baseGameName("Ghost of Tsushima DIRECTOR'S CUT")).toBe("Ghost of Tsushima");
    expect(baseGameName("ELDEN RING Deluxe Edition")).toBe("ELDEN RING");
    expect(baseGameName("Grand Theft Auto V (PlayStation®5)")).toBe("Grand Theft Auto V");
    expect(baseGameName("Marvel's Spider-Man 2")).toBeUndefined();
    expect(baseGameName("Horizon Forbidden West: Burning Shores")).toBeUndefined();
  });
});

describe("finding a Stratege page by name", () => {
  it("takes the trophy list most of the page's images show", () => {
    expect(primaryGameId(cotlHtml)).toBe("NPWR28536_00");
    expect(primaryGameId(fixture("stratege-not-found.html"))).toBeUndefined();
  });

  it("reads the page the name gives, with its own list id", async () => {
    const { fetcher, asked } = site({ [`${COTL_URL}?nax=1`]: cotlHtml });
    const found = await findStrategeGameByName({ name: "Cult of the Lamb", platform: "PS5" }, { fetch: fetcher });
    expect(found).toMatchObject({ platform: "ps5", fetches: 1 });
    expect(found.game?.npCommunicationId).toBe("NPWR28536_00");
    expect(asked).toEqual([`${COTL_URL}?nax=1`]);
  });

  it("tries the name without its edition, then PS4, and stops at six pages", async () => {
    const ps4 = "https://stratege.ru/ps4/games/cult_of_the_lamb/trophies/spisok?nax=1";
    const { fetcher, asked } = site({ [ps4]: cotlHtml });
    const found = await findStrategeGameByName({ name: "Cult of the Lamb: Cultist Edition", platform: "PS5" }, { fetch: fetcher });
    expect(found.platform).toBe("ps4");
    expect(asked.at(-1)).toBe(ps4);
    expect(asked).toContain(`${COTL_URL}?nax=1`);

    const none = site({});
    const missing = await findStrategeGameByName({ name: "Spider-Man: Deluxe Edition", platform: "PS5" }, { fetch: none.fetcher });
    expect(missing).toEqual({ fetches: 6 });
    expect(none.asked).toHaveLength(6);
  });
});

describe("GET /v1/catalog/stratege", () => {
  afterEach(() => vi.unstubAllGlobals());

  it("checks its query", () => {
    expect(parseCatalogQuery(new URLSearchParams("name=Cult%20of%20the%20Lamb"))).toEqual({ name: "Cult of the Lamb", platform: "PS5" });
    expect(parseCatalogQuery(new URLSearchParams("name=X&platform=ps4"))).toEqual({ name: "X", platform: "PS4" });
    expect(() => parseCatalogQuery(new URLSearchParams("name="))).toThrow("name");
    expect(() => parseCatalogQuery(new URLSearchParams("name=X&platform=PS3"))).toThrow("platform");
  });

  it("answers with the list id and the platinum's numbers, and keeps them", async () => {
    const kv = new MemoryKV();
    const { fetcher, asked } = site({ [`${COTL_URL}?nax=1`]: cotlHtml });
    const answer = await lookupCatalogGame({ name: "Cult of the Lamb", platform: "PS5" }, { kv, fetch: fetcher });
    expect(answer.found).toBe(true);
    if (!answer.found) return;
    expect(answer.game).toMatchObject({ npCommunicationId: "NPWR28536_00", npServiceName: "trophy2", platform: "PS5", title: "Cult of the Lamb", url: COTL_URL });
    expect(answer.game.summary?.difficulty).not.toBeNull();
    expect(answer.game.rarity.length).toBeGreaterThan(0);
    expect(kv.store.has("stratege:NPWR28536_00")).toBe(true);

    const again = await lookupCatalogGame({ name: "cult of the lamb ", platform: "PS5" }, { kv, fetch: fetcher });
    expect(again).toEqual(answer);
    expect(asked).toHaveLength(1);
  });

  it("keeps a miss for less long", async () => {
    const kv = new MemoryKV();
    const answer = await lookupCatalogGame({ name: "Nothing", platform: "PS5" }, { kv, fetch: site({}).fetcher });
    expect(answer).toEqual({ found: false });
    expect(kv.ttls.get("catalog2:PS5:nothing")).toBe(3 * 24 * 3600);
  });

  it("keeps nothing when Stratege does not answer", async () => {
    const kv = new MemoryKV();
    let asked = 0;
    const down = (async () => {
      asked += 1;
      throw new Error("timeout");
    }) as unknown as typeof fetch;
    await expect(lookupCatalogGame({ name: "Cult of the Lamb", platform: "PS5" }, { kv, fetch: down })).rejects.toThrow("source_unavailable");
    expect(asked).toBe(1);
    expect(kv.store.size).toBe(0);
    const blocked = (async () => new Response("no", { status: 503 })) as typeof fetch;
    await expect(lookupCatalogGame({ name: "Cult of the Lamb", platform: "PS5" }, { kv, fetch: blocked })).rejects.toThrow("source_unavailable");
    expect(kv.store.size).toBe(0);
  });

  it("takes the person's own list id: only that list's page, a guide's page without a fetch", async () => {
    expect(parseCatalogQuery(new URLSearchParams("name=X&id=NPWR28536_00"))).toEqual({ name: "X", platform: "PS5", id: "NPWR28536_00" });
    expect(() => parseCatalogQuery(new URLSearchParams("name=X&id=CUSA1"))).toThrow("id");

    const kv = new MemoryKV();
    const { fetcher, asked } = site({ [`${COTL_URL}?nax=1`]: cotlHtml });
    // The page shows another list: no answer for this one.
    const other = await lookupCatalogGame({ name: "Cult of the Lamb", platform: "PS5", id: "NPWR99999_00" }, { kv, fetch: fetcher });
    expect(other).toEqual({ found: false });
    expect(kv.store.has("catalog2:id:NPWR99999_00")).toBe(true);

    const own = await lookupCatalogGame({ name: "Cult of the Lamb", platform: "PS5", id: "NPWR28536_00" }, { kv, fetch: fetcher });
    expect(own.found && own.game.npCommunicationId).toBe("NPWR28536_00");
    expect(kv.store.has("catalog2:id:NPWR28536_00")).toBe(true);

    // Read by a guide build before: the kept page answers.
    const fresh = new MemoryKV();
    await fresh.put("stratege:NPWR28536_00", kv.store.get("stratege:NPWR28536_00")!);
    const count = asked.length;
    const kept = await lookupCatalogGame({ name: "Cult of the Lamb", platform: "PS5", id: "NPWR28536_00" }, { kv: fresh, fetch: fetcher });
    expect(kept).toEqual(own);
    expect(asked).toHaveLength(count);
  });

  it("is served without App Attest", async () => {
    const { default: worker } = await import("../src/index");
    vi.stubGlobal("fetch", site({ [`${COTL_URL}?nax=1`]: cotlHtml }).fetcher);
    const env = { ATTEST: new MemoryKV(), QUOTA: new MemoryKV(), GUIDES: new MemoryKV(), ANTHROPIC_API_KEY: "test" } as never;
    const ctx = { waitUntil: () => undefined, passThroughOnException: () => undefined } as never;
    const ok = await worker.fetch(new Request("https://assistant.example/v1/catalog/stratege?name=Cult%20of%20the%20Lamb&platform=PS5"), env, ctx);
    expect(ok.status).toBe(200);
    expect(((await ok.json()) as { found: boolean }).found).toBe(true);
    const bad = await worker.fetch(new Request("https://assistant.example/v1/catalog/stratege?platform=PS5"), env, ctx);
    expect(bad.status).toBe(400);
    const post = await worker.fetch(new Request("https://assistant.example/v1/catalog/stratege?name=X", { method: "POST" }), env, ctx);
    expect(post.status).toBe(405);
  });
});
