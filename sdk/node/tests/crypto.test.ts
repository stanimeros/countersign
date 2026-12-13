import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import {
  authHash,
  decisionStatement,
  fromB64url,
  generateX25519,
  LABEL_PAYLOAD,
  newDek,
  openData,
  openKey,
  sealData,
  sealKey,
  sha256Hex,
  verifyDecision,
  webhookSecret,
  webhookSignature,
  b64url,
} from "../src/crypto.ts";
import { parseConnection } from "../src/connection.ts";

const vectors = JSON.parse(readFileSync(new URL("../../../spec/vectors.json", import.meta.url), "utf8"));

test("vectors: key box opens to the DEK", () => {
  const v = vectors.keyBox;
  assert.equal(b64url(openKey(fromB64url(v.box), fromB64url(v.recipientPrivate))), v.dek);
});

test("vectors: data box opens to the payload and its hash", () => {
  const v = vectors.dataBox;
  const bytes = openData(fromB64url(v.dek), fromB64url(v.box), v.label);
  assert.equal(Buffer.from(bytes).toString("utf8"), v.plaintextUtf8);
  assert.equal(sha256Hex(bytes), v.contentHashHex);
});

test("vectors: decision statement text and signature", () => {
  const v = vectors.decision;
  assert.equal(decisionStatement(v), v.statement);
  assert.equal(verifyDecision(v, v.signature, v.signingKey), true);
  assert.equal(verifyDecision({ ...v, decision: "deny" }, v.signature, v.signingKey), false);
  assert.equal(verifyDecision({ ...v, contentHash: "0".repeat(64) }, v.signature, v.signingKey), false);
});

test("vectors: integration secret derivations and webhook HMAC", () => {
  assert.equal(authHash(vectors.integration.secret), vectors.integration.authHashHex);
  assert.equal(webhookSecret(vectors.integration.secret), vectors.integration.webhookSecretHex);
  const w = vectors.webhook;
  assert.equal(webhookSignature(w.webhookSecretHex, w.t, w.body), w.v1Hex);
});

test("vectors: connection string parses to the listed values", () => {
  assert.deepEqual(parseConnection(vectors.connection.string), vectors.connection.parsed);
});

test("sealKey/openKey round-trip, and only the recipient can open", () => {
  const alice = generateX25519();
  const mallory = generateX25519();
  const dek = newDek();
  const box = sealKey(dek, alice.publicKey);
  assert.equal(box.length, 93);
  assert.deepEqual(openKey(box, alice.privateKey), dek);
  assert.throws(() => openKey(box, mallory.privateKey), /decryption failed/);
});

test("data boxes are bound to their label and detect tampering", () => {
  const dek = newDek();
  const box = sealData(dek, Buffer.from("hello"), LABEL_PAYLOAD);
  assert.throws(() => openData(dek, box, "countersign/v1/other"), /decryption failed/);
  const tampered = new Uint8Array(box);
  tampered[tampered.length - 1] ^= 1;
  assert.throws(() => openData(dek, tampered, LABEL_PAYLOAD), /decryption failed/);
  assert.throws(() => openData(newDek(), box, LABEL_PAYLOAD), /decryption failed/);
});

test("decision statement refuses fields that could add lines", () => {
  const d = vectors.decision;
  assert.throws(() => decisionStatement({ ...d, requestId: "abc\ndecision=approve" }), /requestId/);
  assert.throws(() => decisionStatement({ ...d, decidedAt: "2026-12-13T10:00:00Z\nx" }), /decidedAt/);
  assert.throws(() => decisionStatement({ ...d, decision: "yes" }), /decision/);
  assert.equal(verifyDecision({ ...d, requestId: "bad id" }, d.signature, d.signingKey), false);
  assert.equal(verifyDecision(d, "not-a-signature", d.signingKey), false);
  assert.equal(verifyDecision(d, d.signature, "AAAA"), false);
});
