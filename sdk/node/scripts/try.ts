// Sends one request to your phone and waits for the answer: the end-to-end smoke test.
//   COUNTERSIGN_KEY='cs1.…' npm run try
// The verdict is checked against the device key pinned in the connection string.

import { Countersign } from "../src/index.ts";

const key = process.env.COUNTERSIGN_KEY;
if (!key) {
  console.error("Set COUNTERSIGN_KEY to the connection string from the app (Integrations → Add integration).");
  process.exit(1);
}

const cs = new Countersign(key);
const sent = await cs.request({
  title: "Test: email yourself the March invoice",
  description: `To: you@example.com\nSubject: Invoice 2026-041\n\nThis is a Countersign test sent at ${new Date().toLocaleString()}.`,
  hint: "Countersign test request",
  expiresAt: new Date(Date.now() + 10 * 60 * 1000),
});
console.log(`sent ${sent.id}. Answer it on your phone…`);

const verdict = await cs.wait(sent, 10 * 60 * 1000);
console.log(verdict);
console.log(verdict.approved ? "✓ approved, and the device signature verified" : `✗ not approved (${verdict.status})`);
