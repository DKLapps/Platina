import { vi } from "vitest";
import { MemoryKV } from "./helpers";

// Cloudflare as the builds meet it (developers.cloudflare.com: Workers "Context", Durable Objects
// "Alarms" and "Lifecycle"), on vitest's fake clock:
//   - a Worker's invocation, `ctx.waitUntil` included, is cancelled 30 seconds after its client has
//     gone: from then on nothing it does reaches a binding;
//   - a Durable Object is one instance per name, and its alarm runs whoever is connected.

export const AFTER_DISCONNECT_MS = 30_000;

/** DurableObjectStorage in memory: values are copies, the alarm rings through the fake clock. */
export class MemoryStorage {
  readonly store = new Map<string, unknown>();
  alarm: number | null = null;
  constructor(private readonly ring: () => void) {}
  private timer: ReturnType<typeof setTimeout> | undefined;
  async get<T>(key: string): Promise<T | undefined> {
    return structuredClone(this.store.get(key)) as T | undefined;
  }
  async put<T>(key: string, value: T): Promise<void> {
    this.store.set(key, structuredClone(value));
  }
  async delete(key: string): Promise<boolean> {
    return this.store.delete(key);
  }
  async deleteAll(): Promise<void> {
    this.store.clear();
    await this.deleteAlarm();
  }
  async setAlarm(time: number): Promise<void> {
    clearTimeout(this.timer);
    this.alarm = time;
    this.timer = setTimeout(() => {
      this.alarm = null;
      this.ring();
    }, Math.max(0, time - Date.now()));
    (this.timer as { unref?: () => void }).unref?.();
  }
  async deleteAlarm(): Promise<void> {
    clearTimeout(this.timer);
    this.alarm = null;
  }
}

/** The bindings of code that can be cancelled: what it does afterwards goes nowhere. */
function until<T extends object>(cancelled: () => boolean, binding: T): T {
  return new Proxy(binding, {
    get: (target, name) => {
      const value = Reflect.get(target, name) as unknown;
      if (typeof value !== "function") return value;
      return (...args: unknown[]) => (cancelled() ? new Promise(() => undefined) : (value as (...a: unknown[]) => unknown).apply(target, args));
    },
  });
}
const bindings = (env: Record<string, unknown>, cancelled: () => boolean) =>
  Object.fromEntries(Object.entries(env).map(([name, value]) => [name, value instanceof MemoryKV ? until(cancelled, value) : value]));

interface ObjectClass {
  new (state: { storage: MemoryStorage }, env: never): { fetch(request: Request): Promise<Response>; alarm(): Promise<void> };
}

/** A Durable Object namespace: `restart` drops the instance (a deploy), its storage stays, and an
 * alarm that was running is run again. */
export class MemoryNamespace {
  readonly objects = new Map<string, { storage: MemoryStorage; instance?: InstanceType<ObjectClass>; ringing: boolean }>();
  readonly calls: string[] = [];
  env: Record<string, unknown> = {};
  constructor(private readonly type: ObjectClass) {}
  idFromName(name: string) {
    return name;
  }
  private object(name: string) {
    let object = this.objects.get(name);
    if (!object) {
      object = { storage: new MemoryStorage(() => void this.ring(name)), ringing: false };
      this.objects.set(name, object);
    }
    const { storage } = object;
    if (!object.instance) {
      const gone = () => object.instance !== instance;
      const instance: InstanceType<ObjectClass> = new this.type({ storage: until(gone, storage) }, bindings(this.env, gone) as never);
      object.instance = instance;
    }
    return object as typeof object & { instance: InstanceType<ObjectClass> };
  }
  private async ring(name: string) {
    const object = this.object(name);
    object.ringing = true;
    const { instance } = object;
    await instance.alarm();
    if (object.instance === instance) object.ringing = false;
  }
  get(name: string) {
    return {
      fetch: (url: string, init?: RequestInit) => {
        this.calls.push(name);
        return this.object(name).instance.fetch(new Request(url, init));
      },
    };
  }
  async restart(name: string) {
    const object = this.objects.get(name)!;
    object.instance = undefined;
    if (object.ringing) void this.ring(name);
  }
}

/** One request to the Worker by an app that can leave half way. */
export function invoke(worker: { fetch(request: Request, env: never, ctx: never): Promise<Response> }, request: Request, env: Record<string, unknown>) {
  let cancelled = false;
  const mine = bindings(env, () => cancelled);
  const ctx = { waitUntil: () => undefined, passThroughOnException() {} };
  const response = worker.fetch(request, mine as never, ctx as never);
  let reader: ReadableStreamDefaultReader<Uint8Array> | undefined;
  let text = "";
  const following = response.then(async (r) => {
    reader = r.body?.getReader();
    const decoder = new TextDecoder();
    for (;;) {
      const next = await reader?.read();
      if (!next || next.done) break;
      text += decoder.decode(next.value, { stream: true });
    }
  });
  return {
    response,
    /** The body to its end. */
    body: async () => {
      await following;
      return text;
    },
    soFar: () => text,
    /** The app is closed: the connection goes, and 30 seconds later the invocation. */
    leave: async () => {
      await reader?.cancel();
      setTimeout(() => (cancelled = true), AFTER_DISCONNECT_MS);
    },
  };
}

const setImmediateNow = setImmediate;
/** Lets what does not run on the clock (WebCrypto, streams) finish. */
async function settle() {
  for (let i = 0; i < 5; i++) await new Promise<void>((resolve) => setImmediateNow(resolve));
}

/** Moves the clock on. */
export async function pass(ms: number) {
  await settle();
  for (let left = ms; left > 0; left -= 1_000) {
    await vi.advanceTimersByTimeAsync(Math.min(left, 1_000));
    await settle();
  }
}
