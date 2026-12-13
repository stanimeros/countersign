# Countersign

**Your AI agent proposes. You countersign.**

Countersign is a phone app plus a small hosted service. Your agents and tools ask it for permission before they do
something that matters, such as emailing a client, paying an invoice or deleting data. Your phone buzzes and shows you
exactly what will happen. You approve or deny with Face ID, and the tool acts only on an approval it can verify itself.

The service is something **you don't have to trust**:

- **Approvals are signed on your phone.** The key lives in the Secure Enclave and unlocks only with Face ID. The tool
  checks the signature against your device key, which it pinned when you connected it. A compromised server, a stolen
  API key or a prompt-injected agent can't forge a "yes".
- **Requests are end-to-end encrypted.** The tool encrypts what it wants to do to your device's key. The server relays
  ciphertext and never sees the email, the amount or the recipient.
- **You approve exactly what you saw.** The signature covers a hash of the request's title and description. If
  anything changes after you approve, the tool rejects the approval.

> **Status:** early. The server, the Node SDK and the iOS app work end to end. AGPL-3.0.
>
> Kept deliberately small: two functions and Firestore, with no scheduled jobs, no Storage, no Hosting and no extra
> services.
>
> The Firestore rules are public on purpose. They only let users read their own data, every write goes through
> Functions, and the security comes from the device signatures, not from the rules being secret.

## How it works

```
 Tool / agent (e.g. an email_send tool)       Countersign server             Your iPhone (Countersign app)
 ───────────────────────────────────          ──────────────────             ─────────────────────────────
 1. build the payload, hash it,
    encrypt it to each pinned device
 2. POST /v1/requests  ───────────────────▶  store ciphertext, status=pending
                                             3. push (FCM → APNs) ───────────▶  "Mailer needs your approval"
                                                                               4. read the request (Firestore),
                                                                                  decrypt, check the hash, show it
                                                                               5. Approve → Face ID →
                                                                                  Secure Enclave signs
                                                                                  {requestId, hash, decision, time}
                                             6. ◀──────────── POST decision ──
                                                verify sig, delete ciphertext
 7. ◀─────── webhook (HMAC) or GET poll ───
 8. verify the device signature with the
    PINNED key, check requestId + hash
    → only then act
```

The tool's own check in step 8 is what makes it safe. The server's check in step 6 only keeps junk out.

## Repo

| Folder | What | Stack |
|---|---|---|
| [`spec/`](spec/protocol.md) | Wire format, crypto, API, and the test vectors every implementation must pass | Markdown + JSON |
| `sdk/node/` | For tools: build, encrypt and send a request, verify the decision and webhooks | TypeScript, no dependencies |
| `server/` | Firebase: `api` (HTTP), `requestFinished` (webhook), Firestore rules, and a TTL policy that deletes old requests | Cloud Functions v2 (TypeScript), Firestore, FCM, Auth |
| `app/` | Sign in with Apple, keys (Secure Enclave + Keychain), inbox, request detail, Face ID approve/deny, integrations | Flutter (iOS), Swift for the enclave |

## Pairing and trust

1. Sign in to the app (Sign in with Apple, via Firebase Auth).
2. The app creates a **signing key** (P-256, Secure Enclave, Face ID required) and an **encryption key** (X25519, kept
   in the Keychain), then registers the public halves and its FCM token.
3. **Add an integration** (e.g. "Mailer"). The server returns an id and a secret, shown once. The app builds the
   **connection string** from them and its **own** keys:
   `cs1.<apiBase>.<integrationId>.<secret>.<pinned device keys>`. You put it in the tool's secrets, e.g.
   `COUNTERSIGN_KEY`. The server never sees or builds the pinned keys, so it can't swap in its own.

## Using it from a tool

```ts
import { Countersign } from "@stanimeros/countersign";

const cs = new Countersign(process.env.COUNTERSIGN_KEY);
const sent = await cs.request({
  title: "Email Maria at Acme the March invoice",
  description: "To: maria@acme.gr\nSubject: Invoice 2026-041\n\nDear Maria, …",
  hint: "Mailer wants to email a client", // push text: plaintext, so no secrets
  callbackUrl: "https://example.com/countersign-webhook",
});
// store sent.id + sent.contentHash, then either:
const verdict = await cs.wait(sent); // polling
// or, in the webhook handler:
const event = cs.verifyWebhook(rawBody, req.headers["countersign-signature"]);
const verdict = cs.verify(event.request, stored); // throws on a forged or mismatched answer
if (verdict.approved) send();
```

## Develop

```sh
cd sdk/node && npm install && npm test            # unit tests + spec vectors
cd server/functions && npm install && npm test    # builds, then end-to-end tests on the emulators (needs Java)
cd app && flutter test                           # the app's crypto against spec/vectors.json
cd app && flutter run                            # on a real iPhone: the Secure Enclave and push need one
```

`npm run vectors` (in `sdk/node`) regenerates `spec/vectors.json`.

## Pattern: gating an email tool

An agent's `email_send` tool that should never email anyone without your yes:

1. `email_send` stores the email with the status **`awaiting_approval`**, sends a Countersign request (title: who and
   what; description: recipient, subject, body, attachment names), and keeps `requestId` + `contentHash`. It returns
   `{ pending: true }` to the agent.
2. A webhook handler verifies the HMAC and then the device signature with `cs.verify`, and moves the email in a
   transaction: `awaiting_approval → scheduled` (the normal outbox sends it) on approve, `→ cancelled` on deny.
3. A periodic sweep polls anything still waiting, in case a webhook was lost, and cancels what passed its `expiresAt`.
   Expiry sends no webhook, because the tool set the deadline itself.

## Roadmap

- An MCP proxy that puts any MCP server's tools behind approval, with no code changes in the tool.
- Several approvers per integration (any one, or all of them).
- SDKs beyond Node.
- Android, with the signing key in StrongBox.

## Who can use it, and limits

Anyone with the app. There are no accounts to request and no website: you sign in in the app, tap **Add
integration**, and the app shows the connection string (it contains the API key) to paste into your tool. Revoking the
integration in the app kills the key.

It's free, with limits that keep the hosted service cheap: 60 requests per integration per hour, 5 devices and 20
integrations per account, small payloads (title + description), and at most 5 function instances.

## Self-hosting

The server is a plain Firebase project (Blaze plan, for Cloud Functions):

1. Create a project and point `server/.firebaserc` at it.
2. From `server/`, run `firebase deploy --project <your-project> --force`. This deploys the two functions, the
   Firestore rules and indexes, and the TTL policy that deletes old requests. `--force` accepts the webhook trigger's
   retry policy.
3. Register an iOS app in the project, enable Sign in with Apple in Firebase Auth, and give Cloud Messaging an APNs key.
4. Point the app at your project (`flutterfire configure` in `app/`) and set `apiBase` in `app/lib/src/api.dart` to your
   `api` function's URL.

No domain is needed: `apiBase` travels inside every connection string. The tests use the `demo-countersign` project on
the emulators, so they never touch a real one.
