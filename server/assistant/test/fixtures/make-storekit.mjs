// Generates test/fixtures/storekit.json: a synthetic StoreKit 2 signing chain (a test root, an
// intermediate with Apple's WWDR marker, a leaf with the signed-payload marker) and the leaf's
// key, so the tests can sign transactions the way the App Store does. Real ones are signed by
// Apple's keys, so the tests trust this root instead.
//
//   node test/fixtures/make-storekit.mjs     (needs openssl)

import { execFileSync } from "node:child_process";
import { mkdtempSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";

const dir = mkdtempSync(join(tmpdir(), "storekit-"));
const run = (...args) => execFileSync("openssl", args, { cwd: dir, stdio: ["ignore", "pipe", "pipe"] });

// Root and intermediate on P-384 signed with SHA-384, the leaf on P-256 signed with SHA-256,
// like Apple Root CA - G3, Apple Worldwide Developer Relations CA - G6 and the App Store leaf.
run("req", "-x509", "-newkey", "ec", "-pkeyopt", "ec_paramgen_curve:secp384r1", "-nodes", "-keyout", "root.key", "-out", "root.pem",
  "-days", "9000", "-sha384", "-subj", "/CN=Test Root CA - G3/O=Platina Tests");
writeFileSync(join(dir, "int.ext"), "basicConstraints=critical,CA:true\nkeyUsage=critical,keyCertSign,cRLSign\n1.2.840.113635.100.6.2.1=DER:0500\n");
run("req", "-newkey", "ec", "-pkeyopt", "ec_paramgen_curve:secp384r1", "-nodes", "-keyout", "int.key", "-out", "int.csr",
  "-subj", "/CN=Test WWDR CA - G6/O=Platina Tests");
run("x509", "-req", "-in", "int.csr", "-CA", "root.pem", "-CAkey", "root.key", "-CAcreateserial", "-out", "int.pem",
  "-days", "8000", "-sha384", "-extfile", "int.ext");
writeFileSync(join(dir, "leaf.ext"), "1.2.840.113635.100.6.11.1=DER:0500\n");
run("ecparam", "-name", "prime256v1", "-genkey", "-noout", "-out", "leaf.key");
run("req", "-new", "-key", "leaf.key", "-out", "leaf.csr", "-subj", "/CN=Test Prod ECC Mac App Store and iTunes Store Receipt Signing/O=Platina Tests");
run("x509", "-req", "-in", "leaf.csr", "-CA", "int.pem", "-CAkey", "int.key", "-CAcreateserial", "-out", "leaf.pem",
  "-days", "7000", "-sha256", "-extfile", "leaf.ext");

const der = (name) => run("x509", "-in", name, "-outform", "DER").toString("base64");
const fixture = {
  root: der("root.pem"),
  intermediate: der("int.pem"),
  leaf: der("leaf.pem"),
  leafPrivateKey: run("pkcs8", "-topk8", "-nocrypt", "-in", "leaf.key", "-outform", "DER").toString("base64"),
};
writeFileSync(new URL("./storekit.json", import.meta.url), JSON.stringify(fixture, null, 2) + "\n");
console.log("wrote storekit.json");
