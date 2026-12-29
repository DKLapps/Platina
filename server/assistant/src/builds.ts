// The builder (docs/assistant.md §4a): one Durable Object per guide, walkthrough plan or chapter,
// named by its cache key, that builds it whoever is still connected.
//
// Cloudflare gives a Worker 30 seconds after the app has gone (`ctx.waitUntil`), and a build takes
// a minute or more: it was cut off, paid for and lost. An object's alarm has 15 minutes of its
// own and is run again if the object restarts, so the build runs there. The app's request only
// listens to it.
//
//   nothing stored   the request counts in the quotas, starts the build and listens
//   "job"            a build is under way: the request listens to it and costs nothing
//   "done"           built minutes ago: KV may not show it everywhere yet, so it is answered from
//                    here; then the object forgets everything
//
// A failed build leaves nothing behind: the next request starts a new one.

import Anthropic from "@anthropic-ai/sdk";
import { errorPayload, type ErrorPayload } from "./claude";
import { readConfig, type Config, type Env } from "./config";
import { buildGuide, GUIDE_PROMPT_VERSION, GuideError, guideKey, readGuide, storeGuide, type Guide, type ModelCall } from "./guide";
import { allowFreeGame, type Tier } from "./pro";
import { consumeGuide, quotaRefusal, refund, type Charge } from "./quota";
import { eventStream, type EventStream } from "./sse";
import type { ChapterRequest, GuideRequest } from "./validate";
import {
  buildChapter,
  buildWalkthrough,
  chapterKey,
  readChapter,
  readWalkthrough,
  storeChapter,
  storeWalkthrough,
  WALKTHROUGH_PROMPT_VERSION,
  WalkthroughError,
  walkthroughKey,
  type ChapterSteps,
  type Walkthrough,
} from "./walkthrough";

/** What is built; also the name of the event that carries it. */
export type BuildKind = "guide" | "walkthrough" | "chapter";

/** What the Worker hands over: a checked request of an authenticated caller. */
export interface BuildRequest {
  kind: BuildKind;
  body: GuideRequest | ChapterRequest;
  caller: string;
  tier: Tier;
}

export const BUILD = {
  /** Cloudflare stops an alarm after 15 minutes; the build ends itself a little earlier. */
  deadline: 13 * 60_000,
  /** Runs of one build: a restart of the object (a deploy) starts it again, once. */
  attempts: 2,
  /** How long the result is answered from here. KV can miss a new value for a minute. */
  keep: 10 * 60_000,
  /** The listeners' time to take the last event before the alarm ends. */
  flush: 10_000,
} as const;

/** Stored while the build runs: the game as PSN lists it, and nothing of who asked. */
interface Job {
  kind: BuildKind;
  body: BuildRequest["body"];
  attempts: number;
  /** The model has answered something: the build cost money, and its count stays. */
  modelStarted: boolean;
}

interface Done {
  result: unknown;
  /** Someone was there to get it. */
  delivered: boolean;
  expiresAt: number;
}

/** The part of DurableObjectStorage the builder uses (a fake one in the tests). */
export interface BuilderStorage {
  get<T>(key: string): Promise<T | undefined>;
  put<T>(key: string, value: T): Promise<void>;
  delete(key: string): Promise<unknown>;
  deleteAll(): Promise<void>;
  setAlarm(time: number): Promise<void>;
}

export const promptVersion = (kind: BuildKind) => (kind === "guide" ? GUIDE_PROMPT_VERSION : WALKTHROUGH_PROMPT_VERSION);

/** The build's cache key in GUIDES, and its object's name. */
export function buildKey(kind: BuildKind, body: GuideRequest | ChapterRequest): string {
  const { npCommunicationId: gameId } = body.game;
  if (kind === "guide") return guideKey(gameId, body.language);
  if (kind === "walkthrough") return walkthroughKey(gameId, body.language);
  return chapterKey(gameId, body.language, (body as ChapterRequest).chapterId);
}

/** The built one from the cache. */
export function readBuilt(env: Env, kind: BuildKind, body: GuideRequest | ChapterRequest): Promise<unknown> {
  const { npCommunicationId: gameId } = body.game;
  if (kind === "guide") return readGuide(env.GUIDES, gameId, body.language);
  if (kind === "walkthrough") return readWalkthrough(env.GUIDES, gameId, body.language);
  return readChapter(env.GUIDES, gameId, body.language, (body as ChapterRequest).chapterId);
}

function store(env: Env, kind: BuildKind, result: unknown): Promise<void> {
  if (kind === "guide") return storeGuide(env.GUIDES, result as Guide);
  if (kind === "walkthrough") return storeWalkthrough(env.GUIDES, result as Walkthrough);
  return storeChapter(env.GUIDES, result as ChapterSteps);
}

const json = (body: unknown, status: number) =>
  new Response(JSON.stringify(body), { status, headers: { "content-type": "application/json", "cache-control": "no-store" } });

type Failure = Omit<ErrorPayload, "code"> & { code: string };

const sleep = (ms: number) => new Promise<void>((resolve) => setTimeout(resolve, ms));

class DeadlineError extends Error {}

export class GuideBuilder {
  private readonly storage: BuilderStorage;
  private readonly listeners = new Set<EventStream>();
  /** The build's last step, for whoever joins half way. */
  private step: string | undefined;
  private running = false;
  /** What the build under way took from the quotas, to give back if the model never starts. In
   * memory only, as it names the caller: a restart forgets it. */
  private charge: Charge | undefined;
  /** Requests and the build's end go one after another: a request never lands between them. */
  private turn: Promise<unknown> = Promise.resolve();

  constructor(
    state: { storage: BuilderStorage },
    private readonly env: Env,
  ) {
    this.storage = state.storage;
  }

  /** The Worker's call: the event stream of the build, or the quota's refusal. */
  async fetch(request: Request): Promise<Response> {
    const asked = (await request.json()) as BuildRequest;
    return this.inTurn(() => this.admit(asked));
  }

  async alarm(): Promise<void> {
    if (this.running) return;
    const job = await this.storage.get<Job>("job");
    if (!job) return this.forget();
    this.running = true;
    try {
      await this.run(job);
    } finally {
      this.running = false;
    }
  }

  private inTurn<T>(work: () => Promise<T>): Promise<T> {
    const next = this.turn.then(work, work);
    this.turn = next.catch(() => undefined);
    return next;
  }

  // MARK: - A request

  private async admit(asked: BuildRequest): Promise<Response> {
    const { kind, body, caller, tier } = asked;
    if (await this.storage.get<Job>("job")) {
      // The object restarted and its alarm has not come back yet: go on now.
      if (!this.running) await this.storage.setAlarm(Date.now());
      return this.listen(kind);
    }

    const done = await this.storage.get<Done>("done");
    // A rebuild (`refresh`) is not asked for twice: whoever left before it was ready gets it now.
    if (done && done.expiresAt > Date.now() && (!body.refresh || !done.delivered)) {
      if (!done.delivered) await this.storage.put<Done>("done", { ...done, delivered: true });
      const sse = this.stream(kind);
      void sse.send(kind, done.result).then(() => sse.close());
      return sse.response;
    }

    const config = readConfig(this.env);
    if (tier === "free") {
      // The free tier builds only for the games it already has, up to FREE_GAMES.
      const game = await allowFreeGame(this.env.QUOTA, caller, body.game.npCommunicationId, config);
      if (!game.allowed) return json({ error: "pro", reason: "games", limit: game.limit }, 402);
    }
    const quota = await consumeGuide(this.env.QUOTA, caller, config);
    if (!quota.allowed) return quotaRefusal(quota);

    this.step = undefined;
    this.charge = quota.charge;
    const job: Job = { kind, body, attempts: 0, modelStarted: false };
    // Together: Cloudflare keeps writes sent without a wait between them all or none.
    await Promise.all([this.storage.put("job", job), this.storage.setAlarm(Date.now())]);
    return this.listen(kind);
  }

  private stream(kind: BuildKind): EventStream {
    return eventStream({ "x-platina-prompt": promptVersion(kind) });
  }

  /** A new listener of the build under way: its last step at once, then what comes. */
  private listen(kind: BuildKind): Response {
    const sse = this.stream(kind);
    sse.onDisconnect(() => this.listeners.delete(sse));
    this.listeners.add(sse);
    if (this.step) void sse.send("progress", { step: this.step });
    return sse.response;
  }

  // MARK: - The build

  // Nobody is waited for: an app frozen in the background takes nothing, and must not hold the
  // build up.
  private progress(step: string): void {
    this.step = step;
    for (const sse of this.listeners) void sse.send("progress", { step });
  }

  private async run(stored: Job): Promise<void> {
    const job: Job = { ...stored, attempts: stored.attempts + 1 };
    if (job.attempts > BUILD.attempts) {
      console.log(`${job.kind} error restarted too often`);
      return this.fail(job, { code: "upstream_unavailable", retryable: true });
    }
    await this.storage.put("job", job);

    const stop = new AbortController();
    let timer: ReturnType<typeof setTimeout> | undefined;
    const deadline = new Promise<never>((_, reject) => {
      timer = setTimeout(() => {
        reject(new DeadlineError());
        stop.abort();
      }, BUILD.deadline);
    });
    try {
      const built = await Promise.race([this.build(job, readConfig(this.env), stop.signal), deadline]);
      const kept = () => store(this.env, job.kind, built.result);
      await kept()
        .catch(() => sleep(1_500).then(kept)) // KV takes one write a second per key.
        .catch(() => console.log(`${job.kind} not cached`));
      console.log(`${job.kind} built: ${built.note}`);
      await this.finish(job, built.result);
    } catch (error) {
      const payload = failure(error);
      const status = error instanceof Anthropic.APIError && error.status ? ` ${error.status}` : "";
      console.log(`${job.kind} error ${payload.code}${status}${job.modelStarted ? "" : " refunded"}`);
      await this.fail(job, payload);
    } finally {
      clearTimeout(timer);
    }
  }

  private async build(job: Job, config: Config, signal: AbortSignal): Promise<{ result: unknown; note: string }> {
    const client = new Anthropic({ apiKey: this.env.ANTHROPIC_API_KEY, maxRetries: 1 });
    const call: ModelCall = async (params, onEvent) => {
      const stream = client.beta.messages.stream(params, { signal });
      for await (const event of stream) onEvent(event);
      return stream.finalMessage();
    };
    const options = {
      config,
      call,
      kv: this.env.GUIDES,
      fetch: ((input, init) => fetch(input, init)) as typeof fetch,
      onProgress: (step: string) => this.progress(step),
      onModelStarted: () => {
        if (job.modelStarted) return;
        job.modelStarted = true;
        void this.storage.put("job", { ...job });
      },
    };
    const { game, language } = job.body;
    if (job.kind === "guide") {
      const { guide, calls, strategeFetches, usage } = await buildGuide(game, language, { ...options, refresh: job.body.refresh });
      return { result: guide, note: `calls ${calls}, stratege pages ${strategeFetches}, searches ${usage.web_search_requests}` };
    }
    if (job.kind === "walkthrough") {
      const { walkthrough, calls, usage } = await buildWalkthrough(game, language, options);
      return { result: walkthrough, note: `calls ${calls}, searches ${usage.web_search_requests}` };
    }
    const { chapter, calls, usage } = await buildChapter(game, language, (job.body as ChapterRequest).chapterId, options);
    return { result: chapter, note: `calls ${calls}, searches ${usage.web_search_requests}` };
  }

  private async finish(job: Job, result: unknown): Promise<void> {
    const expiresAt = Date.now() + BUILD.keep;
    const done: Done = { result, delivered: false, expiresAt };
    const { taken } = await this.inTurn(async () => {
      await Promise.all([this.storage.put("done", done), this.storage.delete("job"), this.storage.setAlarm(expiresAt)]);
      return this.end(job.kind, result);
    });
    if (!(await Promise.race([taken, sleep(BUILD.flush).then(() => false)]))) return;
    await this.inTurn(async () => {
      // Unless another build has ended meanwhile.
      if ((await this.storage.get<Done>("done"))?.expiresAt === expiresAt) await this.storage.put<Done>("done", { ...done, delivered: true });
    });
  }

  private async fail(job: Job, payload: Failure): Promise<void> {
    const { taken } = await this.inTurn(async () => {
      await this.storage.deleteAll();
      // A build the model never started cost nothing: its count is given back.
      if (!job.modelStarted && this.charge) await refund(this.env.QUOTA, this.charge).catch(() => undefined);
      return this.end("error", payload);
    });
    await Promise.race([taken, sleep(BUILD.flush)]);
  }

  /** The last event to every listener, and the streams closed. `taken`: whether anyone was there
   * to take it, known only as they read, so nobody's turn waits for it. */
  private end(event: string, data: unknown): { taken: Promise<boolean> } {
    const streams = [...this.listeners];
    this.listeners.clear();
    this.step = undefined;
    const sends = streams.map(async (sse) => {
      const sent = await sse.send(event, data);
      await sse.close();
      return sent;
    });
    return { taken: Promise.all(sends).then((sent) => sent.includes(true)) };
  }

  /** The result has had its minutes here; KV keeps it from now on. */
  private forget(): Promise<void> {
    return this.inTurn(async () => {
      if (await this.storage.get<Job>("job")) return;
      await this.storage.deleteAll();
    });
  }
}

function failure(error: unknown): Failure {
  if (error instanceof GuideError || error instanceof WalkthroughError) return { code: error.code, retryable: error.retryable };
  if (error instanceof DeadlineError) return { code: "upstream_unavailable", retryable: true };
  return errorPayload(error);
}
