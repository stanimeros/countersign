// End to end against the Firebase emulators (`npm test` runs them):
// a user and a simulated phone, an integration, a tool using the real SDK,
// a local webhook receiver, and the security rules.

import { test, before, after } from "node:test";
import assert from "node:assert/strict";
import { createServer, type IncomingHttpHeaders } from "node:http";
import { randomUUID } from "node:crypto";
import type { AddressInfo } from "node:net";
import { initializeApp } from "firebase-admin/app";
import { getFirestore } from "firebase-admin/firestore";
import { Countersign, formatConnection } from "../../../sdk/node/src/index.ts";
import { FakeDevice } from "../../../sdk/node/tests/device.ts";

const PROJECT = "demo-countersign";
const API = `http://127.0.0.1:5001/${PROJECT}/europe-west1/api`;
const AUTH = "http://127.0.0.1:9099/identitytoolkit.googleapis.com/v1";
const FIRESTORE = `http://127.0.0.1:8080/v1/projects/${PROJECT}/databases/(default)/documents`;

const db = getFirestore(initializeApp({ projectId: PROJECT }, "e2e"));

async function signUp(): Promise<string> {
  const res = await fetch(`${AUTH}/accounts:signUp?key=fake`, {
    method: "POST",
    headers: { "content-type": "application/json" },
    body: JSON.stringify({ email: `${randomUUID()}@test.dev`, password: "password123", returnSecureToken: true }),
  });
  return (await res.json()).idToken;
}

async function call(token: string, method: string, path: string, body?: unknown) {
  const res = await fetch(`${API}${path}`, {
    method,
    headers: { authorization: `Bearer ${token}`, "content-type": "application/json" },
    body: body === undefined ? undefined : JSON.stringify(body),
  });
  return { status: res.status, json: await res.json() };
}

/** A user with a registered phone and one integration; returns the tool's SDK client. */
async function setup(name = "Mailer") {
  const token = await signUp();
  const device = new FakeDevice();
  const reg = await call(token, "POST", "/v1/devices", { name: "iPhone", signingKey: device.signingKey, encryptionKey: device.encryptionKey, fcmToken: "fake-token" });
  assert.equal(reg.status, 200, JSON.stringify(reg.json));
  device.id = reg.json.id;
  const integ = await call(token, "POST", "/v1/integrations", { name, deviceId: device.id });
  assert.equal(integ.status, 200, JSON.stringify(integ.json));
  const connection = formatConnection({ apiBase: API, integrationId: integ.json.id, secret: integ.json.secret, devices: [device.pinned] });
  return { token, device, integrationId: integ.json.id as string, cs: new Countersign(connection) };
}

/** What the app does: read the request (Firestore), open it, sign, send the decision. */
async function decide(token: string, device: FakeDevice, id: string, decision: "approve" | "deny") {
  const doc = (await db.collection("requests").doc(id).get()).data()!;
  const payload = device.open(doc.keys[device.id], doc.payload, doc.contentHash);
  const res = await call(token, "POST", `/v1/requests/${id}/decision`, device.decide(id, doc.contentHash, decision));
  return { payload, res };
}

async function until<T>(fn: () => Promise<T | undefined>, ms = 10_000): Promise<T> {
  const end = Date.now() + ms;
  for (;;) {
    const v = await fn();
    if (v !== undefined) return v;
    if (Date.now() > end) throw new Error("timed out");
    await new Promise((r) => setTimeout(r, 200));
  }
}

// A local webhook receiver.
const hooks: { headers: IncomingHttpHeaders; body: string }[] = [];
const receiver = createServer((req, res) => {
  let body = "";
  req.on("data", (c) => (body += c));
  req.on("end", () => {
    hooks.push({ headers: req.headers, body });
    res.writeHead(204).end();
  });
});
let callbackUrl = "";
before(async () => {
  await new Promise<void>((r) => receiver.listen(0, "127.0.0.1", r));
  callbackUrl = `http://127.0.0.1:${(receiver.address() as AddressInfo).port}/hook`;
});
after(() => receiver.close());

const hookFor = (id: string) => until(async () => hooks.find((h) => JSON.parse(h.body).request.id === id));

test("approve: encrypted at rest, signed on the phone, verified by the tool, webhook delivered", async () => {
  const { token, device, cs } = await setup();
  const sent = await cs.request({
    title: "Email Maria at Acme the March invoice",
    description: "To: maria@acme.gr\nDear Maria, the invoice is attached.",
    hint: "Mailer wants to email a client",
    callbackUrl,
  });

  const stored = JSON.stringify((await db.collection("requests").doc(sent.id).get()).data());
  for (const plain of ["Acme", "maria@acme.gr", "Dear Maria"]) assert.ok(!stored.includes(plain), `server stored ${plain}`);
  assert.equal(cs.verify(await cs.get(sent.id), sent).status, "pending");

  const { payload, res } = await decide(token, device, sent.id, "approve");
  assert.equal(payload.title, "Email Maria at Acme the March invoice");
  assert.deepEqual(res, { status: 200, json: { id: sent.id, status: "approved" } });

  const verdict = await cs.wait(sent, 5000, 200);
  assert.equal(verdict.approved, true);
  assert.equal(verdict.decision?.deviceId, device.id);

  // Ciphertext is gone once decided.
  const done = (await db.collection("requests").doc(sent.id).get()).data()!;
  assert.equal(done.payload, undefined);
  assert.equal(done.keys, undefined);

  const hook = await hookFor(sent.id);
  const event = cs.verifyWebhook(hook.body, hook.headers["countersign-signature"] as string);
  assert.equal(event.type, "request.decided");
  assert.equal(cs.verify(event.request, sent).approved, true);
});

test("deny, and the server refuses bad or repeated decisions", async () => {
  const { token, device, cs } = await setup();
  const sent = await cs.request({ title: "Delete client Acme" });
  const doc = (await db.collection("requests").doc(sent.id).get()).data()!;

  // A signature over other content, or from another key, is refused.
  const wrong = device.decide(sent.id, "0".repeat(64), "approve");
  assert.equal((await call(token, "POST", `/v1/requests/${sent.id}/decision`, wrong)).json.error.code, "bad_signature");
  const other = new FakeDevice();
  other.id = device.id;
  const forged = other.decide(sent.id, doc.contentHash, "approve");
  assert.equal((await call(token, "POST", `/v1/requests/${sent.id}/decision`, forged)).json.error.code, "bad_signature");

  // Another user can't see or decide it.
  const stranger = await signUp();
  assert.equal((await call(stranger, "POST", `/v1/requests/${sent.id}/decision`, device.decide(sent.id, doc.contentHash, "approve"))).status, 403);

  const { res } = await decide(token, device, sent.id, "deny");
  assert.equal(res.json.status, "denied");
  assert.equal(cs.verify(await cs.get(sent.id), sent).approved, false);

  const again = await call(token, "POST", `/v1/requests/${sent.id}/decision`, device.decide(sent.id, doc.contentHash, "approve"));
  assert.equal(again.status, 409);
});

test("expiry: a lapsed request can't be approved, and reads say expired", async () => {
  const { token, device, cs } = await setup();
  const sent = await cs.request({ title: "Pay invoice 7", callbackUrl });
  assert.ok((await db.collection("requests").doc(sent.id).get()).get("deleteAt"), "TTL field set");
  const doc = (await db.collection("requests").doc(sent.id).get()).data()!;
  await db.collection("requests").doc(sent.id).update({ expiresAt: new Date(Date.now() - 1000).toISOString() });

  const late = await call(token, "POST", `/v1/requests/${sent.id}/decision`, device.decide(sent.id, doc.contentHash, "approve"));
  assert.equal(late.json.error.code, "expired");
  assert.equal((await cs.get(sent.id)).status, "expired");
  assert.equal(cs.verify(await cs.get(sent.id), sent).approved, false);
  await new Promise((r) => setTimeout(r, 1000));
  assert.ok(!hooks.some((h) => JSON.parse(h.body).request.id === sent.id), "no webhook for an expiry");
});

test("tool auth: wrong secret and revoked integrations are refused", async () => {
  const { token, integrationId, cs } = await setup();
  const bad = new Countersign(formatConnection({ ...cs.connection, secret: "A".repeat(43) }));
  await assert.rejects(bad.request({ title: "x" }), (e: any) => e.status === 401);

  assert.equal((await call(token, "DELETE", `/v1/integrations/${integrationId}`)).status, 200);
  await assert.rejects(cs.request({ title: "x" }), (e: any) => e.status === 401);
});

test("rules: owners read their own requests; nobody reads secrets or other users' data", async () => {
  const { token, integrationId, cs } = await setup();
  const sent = await cs.request({ title: "Rules check" });
  const read = (t: string, path: string) => fetch(`${FIRESTORE}/${path}`, { headers: { authorization: `Bearer ${t}` } }).then((r) => r.status);

  assert.equal(await read(token, `requests/${sent.id}`), 200);
  assert.equal(await read(token, `integrations/${integrationId}`), 200);
  assert.equal(await read(token, `integrationSecrets/${integrationId}`), 403);
  const stranger = await signUp();
  assert.equal(await read(stranger, `requests/${sent.id}`), 403);
  assert.equal(await read(stranger, `integrations/${integrationId}`), 403);
});

test("limits: requests per hour per integration, devices per account", async () => {
  const { token, cs } = await setup();
  for (let i = 0; i < 60; i++) await cs.request({ title: `Request ${i}` });
  await assert.rejects(cs.request({ title: "One too many" }), (e: any) => e.status === 429 && e.code === "rate_limited");

  for (let i = 0; i < 4; i++) {
    const d = new FakeDevice();
    assert.equal((await call(token, "POST", "/v1/devices", { name: `Phone ${i}`, signingKey: d.signingKey, encryptionKey: d.encryptionKey })).status, 200);
  }
  const extra = new FakeDevice();
  assert.equal((await call(token, "POST", "/v1/devices", { name: "Sixth", signingKey: extra.signingKey, encryptionKey: extra.encryptionKey })).status, 429);
});
