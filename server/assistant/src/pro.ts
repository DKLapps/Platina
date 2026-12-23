import { current, fromBase64, signedBy } from "./appattest";
import { APPLE_ROOT_CA_G3_PEM } from "./apple-root";
import type { Config } from "./config";
import { DERError, equalBytes, parseCertificate, pemToDER, type Certificate } from "./der";
import type { KVLike } from "./kv";

// Platina Pro (docs/assistant.md §2): who may use Plati past the free limits. The app sends the
// StoreKit 2 signed transaction of its subscription (`x-platina-pro`, the JWS of
// `Transaction.currentEntitlements`), and the server checks it the way Apple describes
// ("Verifying a signed transaction"): the x5c chain up to Apple Root CA - G3, Apple's marker
// extensions on the leaf and the intermediate, the ES256 signature, then the bundle id, the
// product, the expiry and the revocation. No call to Apple and no store of its own: the proof
// travels with each request.
//
//   x-platina-pro absent        an app before Pro: no free limits (it cannot sell Pro)
//   x-platina-pro ""            the free tier
//   x-platina-pro <JWS>         Pro, when the transaction checks out; the free tier when not
//
// One subscription opens Plati on up to PRO_DEVICES installs (App Attest keys), so a transaction
// copied out of an app does not open it for everyone: `pro:<originalTransactionId>` lists them.

export class ProError extends Error {
  constructor(readonly reason: string) {
    super(reason);
  }
}

export interface ProTransaction {
  originalTransactionId: string;
  productId: string;
  /** Milliseconds since 1970. */
  expiresDate: number;
  environment: string;
}

export interface ProOptions {
  bundleId: string;
  products: Set<string>;
  /** Trust anchors (DER); Apple Root CA - G3 by default. */
  roots?: Uint8Array[];
  now?: Date;
}

/** A renewal the phone has not seen yet: the old transaction still counts for a day. */
const GRACE_MS = 24 * 3600 * 1000;
const DEVICE_LIST_TTL = 400 * 24 * 3600;

// Apple's marker extensions: the leaf of a signed App Store payload and Apple's WWDR intermediate.
const OID_RECEIPT_LEAF = "1.2.840.113635.100.6.11.1";
const OID_WWDR_INTERMEDIATE = "1.2.840.113635.100.6.2.1";

const decoder = new TextDecoder();
const appleRoot = (() => {
  let root: Uint8Array | undefined;
  return () => (root ??= pemToDER(APPLE_ROOT_CA_G3_PEM));
})();

function decodePart<T>(part: string): T {
  try {
    return JSON.parse(decoder.decode(fromBase64(part))) as T;
  } catch {
    throw new ProError("format");
  }
}

/** Checks a StoreKit 2 signed transaction (a JWS) and returns what it says. */
export async function verifyTransaction(jws: string, options: ProOptions): Promise<ProTransaction> {
  const now = options.now ?? new Date();
  const parts = jws.split(".");
  if (parts.length !== 3 || parts.some((part) => part.length === 0)) throw new ProError("format");
  const [headerPart, payloadPart, signaturePart] = parts as [string, string, string];

  const header = decodePart<{ alg?: unknown; x5c?: unknown }>(headerPart);
  if (header.alg !== "ES256") throw new ProError("algorithm");
  if (!Array.isArray(header.x5c) || header.x5c.length !== 3 || !header.x5c.every((c) => typeof c === "string")) {
    throw new ProError("chain");
  }

  let leaf: Certificate, intermediate: Certificate, root: Certificate;
  let rootDER: Uint8Array;
  try {
    const [leafDER, intermediateDER, chainRoot] = (header.x5c as string[]).map(fromBase64) as [Uint8Array, Uint8Array, Uint8Array];
    rootDER = chainRoot;
    leaf = parseCertificate(leafDER);
    intermediate = parseCertificate(intermediateDER);
    root = parseCertificate(rootDER);
  } catch (error) {
    if (error instanceof DERError) throw new ProError("chain");
    throw error;
  }
  // The chain's root must be one we trust, byte for byte; a root the JWS brings means nothing.
  const roots = options.roots ?? [appleRoot()];
  if (!roots.some((trusted) => equalBytes(trusted, rootDER))) throw new ProError("root");
  if (!current(leaf, now) || !current(intermediate, now) || !current(root, now)) throw new ProError("expired_certificate");
  if (!leaf.extensions.has(OID_RECEIPT_LEAF) || !intermediate.extensions.has(OID_WWDR_INTERMEDIATE)) throw new ProError("chain");
  if (!(await signedBy(leaf, intermediate)) || !(await signedBy(intermediate, root))) throw new ProError("chain");

  // ES256: the signature is r‖s over the ASCII of header.payload, with the leaf's P-256 key.
  const key = await crypto.subtle.importKey("spki", leaf.spki, { name: "ECDSA", namedCurve: "P-256" }, false, ["verify"]).catch(() => {
    throw new ProError("chain");
  });
  let signature: Uint8Array;
  try {
    signature = fromBase64(signaturePart);
  } catch {
    throw new ProError("format");
  }
  const signed = new TextEncoder().encode(`${headerPart}.${payloadPart}`);
  if (signature.length !== 64 || !(await crypto.subtle.verify({ name: "ECDSA", hash: "SHA-256" }, key, signature, signed))) {
    throw new ProError("signature");
  }

  const payload = decodePart<Record<string, unknown>>(payloadPart);
  if (payload.bundleId !== options.bundleId) throw new ProError("bundle");
  if (typeof payload.productId !== "string" || !options.products.has(payload.productId)) throw new ProError("product");
  if (payload.revocationDate !== undefined && payload.revocationDate !== null) throw new ProError("revoked");
  if (typeof payload.expiresDate !== "number" || payload.expiresDate + GRACE_MS < now.getTime()) throw new ProError("expired");
  if (typeof payload.originalTransactionId !== "string" || payload.originalTransactionId.length === 0) throw new ProError("format");
  return {
    originalTransactionId: payload.originalTransactionId,
    productId: payload.productId,
    expiresDate: payload.expiresDate,
    environment: typeof payload.environment === "string" ? payload.environment : "Production",
  };
}

export type Tier = "pro" | "free";

/** The caller's tier for this request. `caller` is `key:<App Attest key id>` or `dev`;
 * `header` is `x-platina-pro` (null when the app did not send it). */
export async function tierOf(kv: KVLike, caller: string, header: string | null, config: Config, roots?: Uint8Array[], now = new Date()): Promise<Tier> {
  // The Simulator, an app version that cannot sell Pro, or the free limits switched off.
  if (caller === "dev" || header === null || !config.proEnabled) return "pro";
  if (header === "") return "free";
  let transaction: ProTransaction;
  try {
    transaction = await verifyTransaction(header, { bundleId: config.bundleId, products: config.proProducts, roots, now });
  } catch (error) {
    if (error instanceof ProError) {
      console.log(`pro ${error.reason}`);
      return "free";
    }
    throw error;
  }
  return (await bindDevice(kv, transaction.originalTransactionId, caller, config.proDevices)) ? "pro" : "free";
}

/** Adds the install to the subscription's installs; false when it is new and the list is full. */
async function bindDevice(kv: KVLike, originalTransactionId: string, caller: string, limit: number): Promise<boolean> {
  const key = `pro:${originalTransactionId}`;
  let devices: string[] = [];
  try {
    const parsed: unknown = JSON.parse((await kv.get(key)) ?? "[]");
    if (Array.isArray(parsed)) devices = parsed.filter((d): d is string => typeof d === "string");
  } catch {
    devices = [];
  }
  if (devices.includes(caller)) return true;
  if (devices.length >= limit) {
    console.log("pro devices");
    return false;
  }
  devices.push(caller);
  await kv.put(key, JSON.stringify(devices), { expirationTtl: DEVICE_LIST_TTL }).catch(() => undefined);
  return true;
}

/** The free tier's builds: guides and walkthroughs of up to FREE_GAMES games per install, kept
 * for good. A game already on the list builds as before (its chapters, a rebuilt guide). */
export async function allowFreeGame(kv: KVLike, caller: string, gameId: string, config: Config): Promise<{ allowed: boolean; limit: number }> {
  const key = `free:games:${caller}`;
  let games: string[] = [];
  try {
    const parsed: unknown = JSON.parse((await kv.get(key)) ?? "[]");
    if (Array.isArray(parsed)) games = parsed.filter((g): g is string => typeof g === "string");
  } catch {
    games = [];
  }
  const limit = config.freeGames;
  if (games.includes(gameId)) return { allowed: true, limit };
  if (games.length >= limit) return { allowed: false, limit };
  games.push(gameId);
  await kv.put(key, JSON.stringify(games), { expirationTtl: DEVICE_LIST_TTL }).catch(() => undefined);
  return { allowed: true, limit };
}
