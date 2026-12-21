import { describe, expect, it } from "vitest";
import { fromBase64 } from "../src/appattest";
import { readConfig } from "../src/config";
import { allowFreeGame, ProError, tierOf, verifyTransaction } from "../src/pro";
import { consumeCall } from "../src/quota";
import storekit from "./fixtures/storekit.json";
import { MemoryKV } from "./helpers";

// Platina Pro: StoreKit 2 signed transactions, the caller's tier and the free tier's limits.
// The chain is synthetic (test/fixtures/make-storekit.mjs), so the tests trust its root.

const now = new Date("2027-01-15T12:00:00Z");
const day = 24 * 3600 * 1000;
const roots = [fromBase64(storekit.root)];
const config = readConfig({});

const base64url = (bytes: Uint8Array) => Buffer.from(bytes).toString("base64").replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");
const encode = (value: unknown) => base64url(new TextEncoder().encode(JSON.stringify(value)));

const transaction = (overrides: Record<string, unknown> = {}) => ({
  transactionId: "2000000000000002",
  originalTransactionId: "2000000000000001",
  bundleId: "dakacom.Platina",
  productId: "dakacom.Platina.pro.yearly",
  type: "Auto-Renewable Subscription",
  purchaseDate: now.getTime() - 10 * day,
  expiresDate: now.getTime() + 355 * day,
  environment: "Sandbox",
  ...overrides,
});

async function sign(payload: unknown, header: Record<string, unknown> = {}): Promise<string> {
  const head = encode({ alg: "ES256", x5c: [storekit.leaf, storekit.intermediate, storekit.root], ...header });
  const body = encode(payload);
  const key = await crypto.subtle.importKey("pkcs8", fromBase64(storekit.leafPrivateKey), { name: "ECDSA", namedCurve: "P-256" }, false, ["sign"]);
  const signature = new Uint8Array(await crypto.subtle.sign({ name: "ECDSA", hash: "SHA-256" }, key, new TextEncoder().encode(`${head}.${body}`)));
  return `${head}.${body}.${base64url(signature)}`;
}

const options = { bundleId: "dakacom.Platina", products: config.proProducts, roots, now };

async function reason(jws: string, opts = options): Promise<string> {
  try {
    await verifyTransaction(jws, opts);
    return "accepted";
  } catch (error) {
    if (error instanceof ProError) return error.reason;
    throw error;
  }
}

describe("verifyTransaction", () => {
  it("accepts a current subscription signed by a trusted chain", async () => {
    const result = await verifyTransaction(await sign(transaction()), options);
    expect(result).toEqual({ originalTransactionId: "2000000000000001", productId: "dakacom.Platina.pro.yearly", expiresDate: transaction().expiresDate, environment: "Sandbox" });
  });

  it("trusts only Apple Root CA - G3 by default", async () => {
    expect(await reason(await sign(transaction()), { ...options, roots: undefined as never })).toBe("root");
  });

  it("refuses another app, another product, a refund and an expiry past a day of grace", async () => {
    expect(await reason(await sign(transaction({ bundleId: "dakacom.Tenra" })))).toBe("bundle");
    expect(await reason(await sign(transaction({ productId: "dakacom.Platina.tip" })))).toBe("product");
    expect(await reason(await sign(transaction({ revocationDate: now.getTime() - day })))).toBe("revoked");
    expect(await reason(await sign(transaction({ expiresDate: now.getTime() - 2 * day })))).toBe("expired");
    // A renewal the phone has not picked up yet: the old transaction counts for a day.
    expect(await reason(await sign(transaction({ expiresDate: now.getTime() - day / 2 })))).toBe("accepted");
  });

  it("refuses a changed payload, a short chain and a bad format", async () => {
    const jws = await sign(transaction());
    const [head, , signature] = jws.split(".");
    expect(await reason(`${head}.${encode(transaction({ expiresDate: now.getTime() + 9999 * day }))}.${signature}`)).toBe("signature");
    expect(await reason(await sign(transaction(), { x5c: [storekit.leaf, storekit.root] }))).toBe("chain");
    // The chain without Apple's marker on the leaf: the intermediate where the leaf should be.
    expect(await reason(await sign(transaction(), { x5c: [storekit.intermediate, storekit.intermediate, storekit.root] }))).toBe("chain");
    expect(await reason(await sign(transaction(), { alg: "HS256" }))).toBe("algorithm");
    expect(await reason("not-a-jws")).toBe("format");
  });
});

describe("tierOf", () => {
  it("leaves apps that cannot sell Pro, the Simulator and a switched-off Pro without limits", async () => {
    const kv = new MemoryKV();
    expect(await tierOf(kv, "key:a", null, config, roots, now)).toBe("pro");
    expect(await tierOf(kv, "dev", "", config, roots, now)).toBe("pro");
    expect(await tierOf(kv, "key:a", "", readConfig({ PRO_ENABLED: "false" }), roots, now)).toBe("pro");
  });

  it("gives the free tier to an empty header and to a transaction that does not check out", async () => {
    const kv = new MemoryKV();
    expect(await tierOf(kv, "key:a", "", config, roots, now)).toBe("free");
    expect(await tierOf(kv, "key:a", await sign(transaction({ expiresDate: now.getTime() - 5 * day })), config, roots, now)).toBe("free");
  });

  it("opens Pro on up to PRO_DEVICES installs of one subscription", async () => {
    const kv = new MemoryKV();
    const small = readConfig({ PRO_DEVICES: "2" });
    const jws = await sign(transaction());
    expect(await tierOf(kv, "key:a", jws, small, roots, now)).toBe("pro");
    expect(await tierOf(kv, "key:b", jws, small, roots, now)).toBe("pro");
    expect(await tierOf(kv, "key:c", jws, small, roots, now)).toBe("free");
    // An install already on the list stays Pro.
    expect(await tierOf(kv, "key:a", jws, small, roots, now)).toBe("pro");
    expect(JSON.parse(kv.store.get("pro:2000000000000001")!)).toEqual(["key:a", "key:b"]);
  });
});

describe("the free tier", () => {
  it("builds for FREE_GAMES games per install, and keeps building for them", async () => {
    const kv = new MemoryKV();
    expect(await allowFreeGame(kv, "key:a", "NPWR1_00", config)).toEqual({ allowed: true, limit: 1 });
    expect(await allowFreeGame(kv, "key:a", "NPWR1_00", config)).toEqual({ allowed: true, limit: 1 });
    expect(await allowFreeGame(kv, "key:a", "NPWR2_00", config)).toEqual({ allowed: false, limit: 1 });
    expect((await allowFreeGame(kv, "key:b", "NPWR2_00", config)).allowed).toBe(true);
  });

  it("has a smaller month of chat calls, counted on the same key as Pro", async () => {
    const kv = new MemoryKV();
    const small = readConfig({ FREE_MONTHLY_CALLS: "1", MONTHLY_CALLS: "3" });
    expect((await consumeCall(kv, "key:a", small, now, "free")).allowed).toBe(true);
    expect(await consumeCall(kv, "key:a", small, now, "free")).toMatchObject({ allowed: false, reason: "free", limit: 1 });
    // Subscribed: the same month goes on to the Pro limit.
    expect(await consumeCall(kv, "key:a", small, now, "pro")).toMatchObject({ allowed: true, used: 2, limit: 3 });
  });

  it("uses the contract's defaults", () => {
    expect(config).toMatchObject({ proEnabled: true, proDevices: 10, freeMonthlyCalls: 60, freeGames: 1, bundleId: "dakacom.Platina" });
    expect(config.proProducts).toEqual(new Set(["dakacom.Platina.pro.monthly", "dakacom.Platina.pro.yearly"]));
  });
});
