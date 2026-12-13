# Countersign protocol, v1

The wire format and crypto shared by the server (`server/`), the Node SDK (`sdk/node/`) and the app (`app/`).
`vectors.json` holds fixed test vectors. Every implementation must pass them.

Encoding conventions:
- **b64url:** base64url without padding (RFC 4648 §5).
- **hex:** lowercase.
- **Times:** ISO 8601 UTC with `Z`, milliseconds optional (`2026-12-13T10:00:00.000Z`).
- **Ids:** 16–64 characters of `[A-Za-z0-9_-]`. The server assigns them.

## Keys

Each device holds two key pairs:

| Key | Algorithm | Public form | Where the private key lives |
|---|---|---|---|
| Signing | ECDSA P-256 | b64url of the 65-byte uncompressed point (`0x04 ‖ X ‖ Y`) | Secure Enclave / StrongBox, biometric-gated |
| Encryption | X25519 | b64url of the 32-byte public key | Keychain / Keystore |

## Connection string

The app builds the connection string from its own key material. The server never builds or sees the pinned keys
inside it.

```
cs1.<b64url(apiBase)>.<integrationId>.<secret>.<b64url(JSON devices)>
```

- `apiBase`: the `api` function's URL, e.g. `https://europe-west1-<project>.cloudfunctions.net/api`, with no trailing
  slash. Endpoints are `apiBase + "/v1/…"`.
- `secret`: 32 random bytes, b64url.
- `devices`: `[{"id": deviceId, "sk": signingKey, "ek": encryptionKey}, …]`, the pinned devices.

Derived values (`H` = SHA-256, `‖` = concatenation, `0x00` a single zero byte):
- `authHash = hex(H("countersign/v1/auth" ‖ 0x00 ‖ secret))`: the server stores only this.
- `webhookSecret = hex(H("countersign/v1/webhook" ‖ 0x00 ‖ secret))`: the HMAC key for webhooks. The server stores it
  and the tool derives it.
- The tool authenticates with `Authorization: Bearer <integrationId>.<secret>`.

## Request encryption

The tool picks a random 32-byte **DEK** for each request.

**Data box** (the payload): `0x01 ‖ nonce(12) ‖ AES-256-GCM(DEK, nonce, plaintext, aad=label)`. The 16-byte tag is
appended to the ciphertext. `label` is the UTF-8 of `countersign/v1/payload`.

**Key box** (the DEK, sealed once for each pinned device):
```
eph            = fresh X25519 key pair
shared         = X25519(eph.private, device.ek)
k              = HKDF-SHA256(ikm = shared, salt = eph.public ‖ device.ek, info = "countersign/v1/dek", L = 32)
keyBox         = 0x01 ‖ eph.public(32) ‖ nonce(12) ‖ AES-256-GCM(k, nonce, DEK, aad = "countersign/v1/dek")
```
The result is 93 bytes, sent as b64url.

## Payload

UTF-8 JSON. `contentHash = hex(SHA-256(payload bytes))` is computed over **the exact bytes that were encrypted**, so
no canonical form is needed. The app decrypts, checks the hash, then parses.

```json
{
  "v": 1,
  "title": "Email Maria at Acme the March invoice",
  "description": "Plain text, shown in full. Optional.",
  "createdAt": "2026-12-13T10:00:00.000Z",
  "expiresAt": "2026-12-14T10:00:00.000Z"
}
```

The app shows the title and the description, with Approve and Decline. Nothing more.

## Decision statement

The device signs this UTF-8 text: six lines joined by `\n`, with no trailing newline.

```
countersign/v1/decision
requestId=<id>
contentHash=<hex64>
decision=<approve|deny>
decidedAt=<time>
deviceId=<id>
```

Signature: ECDSA P-256 with SHA-256, **DER**-encoded (the native Secure Enclave output), sent as b64url.

A tool accepts an approval only if **all** of these hold:
1. `deviceId` is one of its pinned devices.
2. The signature verifies with that device's pinned `sk`.
3. `requestId` and `contentHash` equal the values the tool itself created.
4. `decision` is `approve`.

The server's own check of the signature only keeps junk out. The tool's check is what makes an approval safe.

## Webhooks

When a request is approved or denied, the server POSTs to the request's `callbackUrl`:

```
Countersign-Signature: t=<unix seconds>,v1=<hex(HMAC-SHA256(webhookSecret, t + "." + rawBody))>
```
```json
{ "type": "request.decided", "request": { "id": "…", "status": "approved", "contentHash": "…", "expiresAt": "…",
  "decision": { "decision": "approve", "decidedAt": "…", "deviceId": "…", "signature": "…" } } }
```

`type` is always `request.decided`. There is no webhook for expiry: the tool set `expiresAt`, so it knows when a
request lapses, and the SDK reports a pending request past it as `expired`. A non-2xx answer is retried for up to 24 h. The webhook HMAC only
authenticates the transport. The decision signature must still be verified.

## HTTP API

Errors come back as `{ "error": { "code": "…", "message": "…" } }` with a 4xx/5xx status.

**Tool** (`Authorization: Bearer <integrationId>.<secret>`):

| Method | Path | Body → Response |
|---|---|---|
| `POST` | `/v1/requests` | `{ payload, keys: {deviceId: keyBox}, contentHash, expiresAt, hint?, callbackUrl? }` → `{ id, status, expiresAt }` |
| `GET` | `/v1/requests/:id` | → `{ id, status, contentHash, expiresAt, decision? }` |

**App** (`Authorization: Bearer <Firebase ID token>`):

| Method | Path | Body → Response |
|---|---|---|
| `POST` | `/v1/devices` | `{ name, signingKey, encryptionKey, fcmToken? }` → `{ id }` |
| `PATCH` | `/v1/devices/:id` | `{ name?, fcmToken? }` → `{ id }` |
| `POST` | `/v1/integrations` | `{ name, deviceId }` → `{ id, secret }`. The app builds the connection string. |
| `DELETE` | `/v1/integrations/:id` | → `{ id }` (revokes it) |
| `POST` | `/v1/requests/:id/decision` | `{ deviceId, decision, decidedAt, signature }` → `{ id, status }` |

Statuses: `pending` → `approved` | `denied` | `expired`. Expiry is applied lazily, whenever a request is read or
decided; there's no scheduled job. When a request leaves `pending`, the server deletes its `payload` and `keys`. Every
request has `deleteAt = expiresAt + 30 days`, and a Firestore TTL policy deletes it after that. The app keeps its own
history.

The app reads its requests, devices and integrations straight from Firestore. The security rules allow owner reads
and nothing else.

Limits (`429 rate_limited` when exceeded): 60 requests per integration per hour, 5 devices and 20 active integrations
per account, `payload` ≤ 32 KB (b64url), `hint` ≤ 120 characters, `expiresAt` from 1 minute to 7 days ahead.
`callbackUrl` must be `https://` on a named host.
