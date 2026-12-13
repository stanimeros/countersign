// A small router for the one `api` HTTPS function, plus errors and the two
// kinds of caller authentication (tools: integration secret; app: Firebase ID token).

import type { Request } from "firebase-functions/v2/https";
import type { Response } from "express";
import { logger } from "firebase-functions/v2";
import type { Deps } from "./store.ts";
import { COL } from "./store.ts";
import { authHash, ID_RE, safeEqual } from "./crypto.ts";

export class HttpError extends Error {
  status: number;
  code: string;
  constructor(status: number, code: string, message: string) {
    super(message);
    this.status = status;
    this.code = code;
  }
}

export const bad = (message: string, code = "invalid") => new HttpError(400, code, message);
export const notFound = (what = "Not found") => new HttpError(404, "not_found", what);
export const conflict = (message: string, code = "conflict") => new HttpError(409, code, message);
const unauthorized = (message = "Invalid credentials") => new HttpError(401, "unauthorized", message);

export interface Ctx {
  req: Request;
  res: Response;
  params: Record<string, string>;
  deps: Deps;
}

type Handler = (ctx: Ctx) => Promise<unknown>;

interface Route {
  method: string;
  re: RegExp;
  keys: string[];
  handler: Handler;
}

export class Router {
  private routes: Route[] = [];

  on(method: string, pattern: string, handler: Handler): this {
    const keys: string[] = [];
    const re = new RegExp(
      "^" + pattern.replace(/:([a-zA-Z]+)/g, (_, k: string) => (keys.push(k), "([^/]+)")) + "/?$",
    );
    this.routes.push({ method, re, keys, handler });
    return this;
  }

  async handle(req: Request, res: Response, deps: Deps): Promise<void> {
    try {
      const path = req.path || "/";
      const matches = this.routes.filter((r) => r.re.test(path));
      if (!matches.length) throw notFound(`No route for ${path}`);
      const route = matches.find((r) => r.method === req.method);
      if (!route) throw new HttpError(405, "method_not_allowed", `${req.method} not allowed on ${path}`);
      const m = path.match(route.re)!;
      const params: Record<string, string> = {};
      route.keys.forEach((k, i) => (params[k] = decodeURIComponent(m[i + 1])));
      const result = await route.handler({ req, res, params, deps });
      if (!res.headersSent) res.status(200).json(result ?? {});
    } catch (err) {
      if (err instanceof HttpError) {
        if (!res.headersSent) res.status(err.status).json({ error: { code: err.code, message: err.message } });
        return;
      }
      logger.error("api: unhandled error", { path: req.path, method: req.method, error: String((err as Error)?.stack || err) });
      if (!res.headersSent) res.status(500).json({ error: { code: "internal", message: "Internal error" } });
    }
  }
}

function bearer(req: Request): string {
  const h = String(req.get("authorization") || "");
  const m = h.match(/^Bearer\s+(\S+)$/i);
  if (!m) throw unauthorized("Missing Authorization: Bearer …");
  return m[1];
}

export interface Integration {
  id: string;
  uid: string;
  name: string;
  deviceIds: string[];
}

/** A tool: `Bearer <integrationId>.<secret>`, checked against the stored hash; revoked integrations are refused. */
export async function toolAuth(ctx: Ctx): Promise<Integration> {
  const token = bearer(ctx.req);
  const dot = token.indexOf(".");
  const id = dot > 0 ? token.slice(0, dot) : "";
  const secret = dot > 0 ? token.slice(dot + 1) : "";
  if (!ID_RE.test(id) || !secret) throw unauthorized();
  const [integ, sec] = await Promise.all([
    ctx.deps.db.collection(COL.integrations).doc(id).get(),
    ctx.deps.db.collection(COL.integrationSecrets).doc(id).get(),
  ]);
  const stored = sec.exists ? String(sec.get("authHash") || "") : "";
  // Compare even when the integration is missing, so timing says nothing about which ids exist.
  const ok = safeEqual(authHash(secret), stored || "x");
  if (!ok || !integ.exists || !stored) throw unauthorized();
  if (integ.get("revokedAt")) throw unauthorized("This integration was revoked");
  return { id, uid: integ.get("uid"), name: integ.get("name"), deviceIds: integ.get("deviceIds") || [] };
}

/** The app: a Firebase ID token. Returns the user id. */
export async function appAuth(ctx: Ctx): Promise<string> {
  const token = bearer(ctx.req);
  try {
    const decoded = await ctx.deps.auth.verifyIdToken(token);
    return decoded.uid;
  } catch {
    throw unauthorized("Invalid or expired ID token");
  }
}

/** The JSON body as an object (never an array or primitive). */
export function jsonBody(ctx: Ctx): Record<string, unknown> {
  const body = ctx.req.body;
  if (!body || typeof body !== "object" || Array.isArray(body) || Buffer.isBuffer(body)) throw bad("Expected a JSON object body");
  return body as Record<string, unknown>;
}
