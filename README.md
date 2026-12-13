# Countersign

**Your agent proposes. You countersign.**

AI agents are great right up until one emails your biggest client at 3 a.m. Countersign is a permission slip for
software: before a tool does something that matters, it asks you. Your phone buzzes, you see exactly what will happen,
and you approve or deny with Face ID.

```
agent: "I'd like to pay invoice #041, €1,240 to Acme."
  └─▶ 📱 bzzt  →  you read it  →  Face ID  →  ✅
        └─▶ the tool checks your phone's signature, then pays
```

## Why you can trust it (even if you don't trust us)

- **Only your phone can say yes.** Approvals are signed by a key locked in your iPhone's Secure Enclave. A hacked
  server, a leaked API key or a prompt-injected agent can't fake one.
- **We can't read your requests.** They're end-to-end encrypted to your phone. The server only passes along noise.
- **You approve what you saw, and nothing else.** If a single character changes after you tap approve, the tool
  rejects it.

## Use it

1. Get the app, sign in, tap **Add integration**, copy the connection string.
2. Put it in your tool as `COUNTERSIGN_KEY`.
3. Ask before acting:

```ts
import { Countersign } from "@stanimeros/countersign";

const cs = new Countersign(process.env.COUNTERSIGN_KEY);

const sent = await cs.request({
  title: "Email Maria the March invoice",
  description: "To: maria@acme.gr\nSubject: Invoice 2026-041\n\nDear Maria, …",
  hint: "Mailer wants to email a client", // shown in the push, so keep secrets out
});

const verdict = await cs.wait(sent); // or get a webhook: cs.verifyWebhook + cs.verify
if (verdict.approved) sendEmail();
```

That's it. Revoke the integration in the app and the key stops working.

## What's inside

| Folder | What |
|---|---|
| [`spec/`](spec/protocol.md) | The protocol and test vectors. Pass them and you can talk to Countersign from any language. |
| `sdk/node/` | The TypeScript SDK for tools. No dependencies. |
| `server/` | The hosted relay (Firebase). It stores ciphertext, sends pushes and delivers webhooks. |
| `app/` | The iPhone app (Flutter + Swift for the Secure Enclave). |

The keys, the crypto, the webhooks and the HTTP API are all in [`spec/protocol.md`](spec/protocol.md).

## Develop

```sh
cd sdk/node && npm install && npm test           # SDK + spec vectors
cd server/functions && npm install && npm test   # end-to-end on the emulators (needs Java)
cd app && flutter test                          # app crypto vs spec/vectors.json
cd app && flutter run                           # needs a real iPhone (Secure Enclave, push)
```

## Next up

- An MCP proxy: put any MCP server's tools behind approval, no code changes.
- Instructions for coding agents to wire Countersign into a tool in any language.
- More than one approver per integration.
- Android.

## Status

Early, but it works end to end. Free to use, within fair limits (60 requests per integration per hour). Licensed
AGPL-3.0.
