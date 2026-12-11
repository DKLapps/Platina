import { STRATEGE_MISS_TTL, STRATEGE_TTL, strategeKey } from "./guide";
import type { KVLike } from "./kv";
import { findStrategeGameByName, slugFromUrl, type StrategeGame, type StrategePlatform } from "./stratege";

// A store game nobody in the app has played (docs/assistant.md §10): the phone finds it in
// PlayStation's catalog, but Sony links a store title to its trophy list only for an account
// that played it. Stratege.ru's page of the game carries the list's id in its trophy images, and
// the numbers that help decide whether to play: the platinum's difficulty and hours, how many
// players got it, each trophy's PSN rarity. Read without a model; kept in KV.
//
//   GET /v1/catalog/stratege?name=Cult%20of%20the%20Lamb&platform=PS5
//
// The person's own games ask too, with their list's id (`&id=NPWR28536_00`): the library's
// "quick platinums" order and Plati's advice on what to finish take the hours and difficulty from
// here. Then only a page of that list counts, and a page a guide build already read is not
// fetched again.

const NAME_MAX = 200;
const lookupKey = (platform: string, name: string) => `catalog2:${platform}:${name.trim().toLowerCase()}`;
const listKey = (id: string) => `catalog2:id:${id}`;
const LIST_ID = /^NPWR\d{5}_\d{2}$/;

export interface CatalogQuery {
  name: string;
  platform: "PS5" | "PS4";
  /** The person's own game: its trophy list. */
  id?: string;
}

export interface CatalogSummary {
  difficulty: number | null;
  hoursMin: number | null;
  hoursMax: number | null;
  playthroughs: number | null;
  onlineTrophies: number | null;
  missableTrophies: number | null;
  glitchedTrophies: number | null;
  difficultyAffects: boolean | null;
}

export interface CatalogGame {
  /** The trophy list: what PSN's trophy endpoints take. */
  npCommunicationId: string;
  /** `trophy2` (PS5) or `trophy` (PS4). */
  npServiceName: "trophy2" | "trophy";
  platform: "PS5" | "PS4";
  title: string;
  url: string;
  owners: number | null;
  /** Of Stratege's players who have the game, %. */
  platinumPercent: number | null;
  averagePlatinumHours: number | null;
  summary: CatalogSummary | null;
  /** PSN rarity, %, by trophyId: Sony gives it only to an account that played the game. */
  rarity: { id: number; rate: number }[];
}

export type CatalogAnswer = { found: true; game: CatalogGame } | { found: false };

export class CatalogError extends Error {
  constructor(readonly reason: string) {
    super(reason);
  }
}

/** The query's name and platform, or the reason it is refused. */
export function parseCatalogQuery(params: URLSearchParams): CatalogQuery {
  const name = (params.get("name") ?? "").trim();
  if (name.length === 0 || name.length > NAME_MAX || /[\u0000-\u001f]/.test(name)) throw new CatalogError("name");
  const raw = (params.get("platform") ?? "PS5").toUpperCase();
  if (raw !== "PS5" && raw !== "PS4") throw new CatalogError("platform");
  const id = params.get("id");
  if (id === null) return { name, platform: raw };
  if (!LIST_ID.test(id)) throw new CatalogError("id");
  return { name, platform: raw, id };
}

export function catalogGame(page: StrategeGame, platform: StrategePlatform): CatalogGame {
  const summary = page.summary;
  return {
    npCommunicationId: page.npCommunicationId,
    npServiceName: platform === "ps5" ? "trophy2" : "trophy",
    platform: platform === "ps5" ? "PS5" : "PS4",
    title: page.title,
    url: page.url,
    owners: page.owners,
    platinumPercent: page.platinumPercent,
    averagePlatinumHours: page.averagePlatinumHours,
    summary: summary
      ? {
          difficulty: summary.difficulty,
          hoursMin: summary.hoursMin,
          hoursMax: summary.hoursMax,
          playthroughs: summary.playthroughs,
          onlineTrophies: summary.onlineTrophies,
          missableTrophies: summary.missableTrophies,
          glitchedTrophies: summary.glitchedTrophies,
          difficultyAffects: summary.difficultyAffects,
        }
      : null,
    rarity: page.trophies.flatMap((t) => (t.number !== null && t.psnRarity !== null ? [{ id: t.number, rate: t.psnRarity }] : [])),
  };
}

/** The game's answer: from KV, or found on Stratege now and kept (a miss for less long). The
 * parsed page is also kept where a guide build looks for it, so the guide does not fetch it. */
export async function lookupCatalogGame(query: CatalogQuery, options: { kv: KVLike; fetch: typeof fetch }): Promise<CatalogAnswer> {
  const key = query.id ? listKey(query.id) : lookupKey(query.platform, query.name);
  const cached = await options.kv.get(key).catch(() => null);
  if (cached) {
    try {
      return JSON.parse(cached) as CatalogAnswer;
    } catch {
      // Unreadable: look again.
    }
  }
  if (query.id) {
    const read = await guidePage(query.id, options.kv);
    if (read) return read;
  }
  const found = await findStrategeGameByName(query.id ? { ...query, npCommunicationId: query.id } : query, { fetch: options.fetch });
  if (found.unavailable) throw new CatalogError("source_unavailable");
  const answer: CatalogAnswer = found.game && found.platform ? { found: true, game: catalogGame(found.game, found.platform) } : { found: false };
  await options.kv.put(key, JSON.stringify(answer), { expirationTtl: answer.found ? STRATEGE_TTL : STRATEGE_MISS_TTL }).catch(() => undefined);
  if (found.game) {
    await options.kv
      .put(strategeKey(found.game.npCommunicationId), JSON.stringify({ game: found.game }), { expirationTtl: STRATEGE_TTL })
      .catch(() => undefined);
  }
  return answer;
}

/** The page a guide build of the list already read (`stratege:<NPWR>`), as an answer. */
async function guidePage(id: string, kv: KVLike): Promise<CatalogAnswer | undefined> {
  const raw = await kv.get(strategeKey(id)).catch(() => null);
  if (!raw) return undefined;
  try {
    const kept = JSON.parse(raw) as { game?: StrategeGame };
    if (!kept.game) return undefined;
    const platform = slugFromUrl(kept.game.url)?.platform;
    return platform ? { found: true, game: catalogGame(kept.game, platform) } : undefined;
  } catch {
    return undefined;
  }
}
