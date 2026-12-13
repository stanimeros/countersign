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

> **Status:** the server, Node SDK and iOS app are written. Next: TestFlight and the first real integration.
>
> **Scope:** public repo (portfolio), AGPL-3.0. iOS only, through TestFlight internal testing (each build expires after
> 90 days and has to be re-uploaded). Kept deliberately small: two functions and Firestore, with no scheduled jobs,
> no Storage, no Hosting and no extra services.
>
> The Firestore rules are public on purpose. They only let users read their own data, every write goes through
> Functions, and the security comes from the device signatures, not from the rules being secret.

## How it works

```
 Tool / agent (e.g. HQ's email_send)          Countersign server             Your iPhone (Countersign app)
 ───────────────────────────────────          ──────────────────             ─────────────────────────────
 1. build the payload, hash it,
    encrypt it to each pinned device
 2. POST /v1/requests  ───────────────────▶  store ciphertext, status=pending
                                             3. push (FCM → APNs) ───────────▶  "HQ needs your approval"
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
3. **Add an integration** (e.g. "HQ"). The server returns an id and a secret, shown once. The app builds the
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
  hint: "HQ wants to email a client", // push text: plaintext, so no secrets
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

## First integration: stanimeros HQ `email_send`

Today `email_send` sends right away, and the "ask the owner first" rule is only a line in the MCP instructions. With
Countersign:

1. `email_send` writes the `crm_emails` doc with the status **`awaiting_approval`**, sends a Countersign request (title:
   who and what; description: recipient, subject, body, attachment names), and stores `requestId` + `contentHash`. It returns
   `{ pending: true, emailId }`.
2. A `countersignWebhook` function verifies the HMAC and then the device signature, and flips the doc in a
   transaction: `awaiting_approval → scheduled` (the existing outbox sends it) on approve, `→ cancelled` on deny.
3. Every email needs approval. One that's never answered is cancelled by HQ after its `expiresAt` (24 h): expiry sends
   no webhook, because the tool set the deadline itself.

## Phases

1. ~~Spec, SDK, server~~ (written; run the tests).
2. App: onboarding and keys, inbox, detail, approve/deny, integrations. TestFlight.
3. HQ integration, end to end on a real email to yourself.
4. Demo video, LinkedIn/X post, public repo.
5. Later, maybe: an MCP proxy that gates any MCP server's tools, several approvers, Android.

## Who can use it, and limits

Anyone with the app. There are no accounts to request and no website: you sign in in the app, tap **Add
integration**, and the app shows the connection string (it contains the API key) to paste into your tool. Revoking the
integration in the app kills the key.

It's free, with limits that keep the hosted service cheap: 60 requests per integration per hour, 5 devices and 20
integrations per account, small payloads (title + description), and at most 5 function instances. The project has a
€5 budget alert.

## Deployment

The project is `countersign-stanimeros` (Blaze, europe-west1). Deploy from `server/` with
`firebase deploy --project prod --force` (`--force` accepts the webhook trigger's retry policy). Tests use the
`demo-countersign` project on the emulators, so they never touch production.

The iOS app is registered in Firebase (`app/lib/firebase_options.dart`, `app/ios/Runner/GoogleService-Info.plist`).
Still to set up: Sign in with Apple in Firebase Auth, an APNs key uploaded to FCM, the bundle id
`com.stanimeros.countersign` with the Sign in with Apple and Push capabilities, and a development team in Xcode. No domain is needed: `apiBase` is the `api` function's URL, and it travels inside the
connection string.
