// A simulated phone for tests: the same key material and steps as the app,
// with a software P-256 key standing in for the Secure Enclave.

import { generateKeyPairSync, sign } from "node:crypto";
import {
  b64url,
  decisionStatement,
  fromB64url,
  generateX25519,
  LABEL_PAYLOAD,
  openData,
  openKey,
  sha256Hex,
  type DecisionValue,
} from "../src/crypto.ts";

export class FakeDevice {
  id = "";
  readonly signing = generateKeyPairSync("ec", { namedCurve: "P-256" });
  readonly encryption = generateX25519();

  /** 65-byte uncompressed point, b64url. */
  get signingKey(): string {
    const jwk = this.signing.publicKey.export({ format: "jwk" });
    return b64url(Buffer.concat([Buffer.of(4), Buffer.from(jwk.x as string, "base64url"), Buffer.from(jwk.y as string, "base64url")]));
  }

  get encryptionKey(): string {
    return b64url(this.encryption.publicKey);
  }

  get pinned() {
    return { id: this.id, sk: this.signingKey, ek: this.encryptionKey };
  }

  /** Opens a request the way the app does: key box → DEK → payload, then checks the hash. */
  open(keyBox: string, payloadBox: string, contentHash: string) {
    const dek = openKey(fromB64url(keyBox), this.encryption.privateKey);
    const bytes = openData(dek, fromB64url(payloadBox), LABEL_PAYLOAD);
    if (sha256Hex(bytes) !== contentHash) throw new Error("content hash mismatch");
    return JSON.parse(Buffer.from(bytes).toString("utf8"));
  }

  /** Signs a decision (DER, b64url), as the Secure Enclave would after Face ID. */
  decide(requestId: string, contentHash: string, decision: DecisionValue, decidedAt = new Date().toISOString()) {
    const statement = decisionStatement({ requestId, contentHash, decision, decidedAt, deviceId: this.id });
    const signature = b64url(sign("sha256", Buffer.from(statement, "utf8"), { key: this.signing.privateKey, dsaEncoding: "der" }));
    return { deviceId: this.id, decision, decidedAt, signature };
  }
}
