// PokéPop relay: lets agents that run in the cloud (Muse, Grok Bot, ChatGPT, Claude on the web...)
// tell a PokéPop on someone's Mac what they are doing.
//
//   POST {base}/api/mailboxes              make a mailbox; returns a read token and a send token
//   GET  {base}/api/inbox                  the pet collects its messages (Bearer read token); waits up to 25 s
//   DELETE {base}/api/mailboxes            remove the mailbox and everything in it (Bearer read token)
//   POST {base}/mcp/{send token}/{agent}   MCP endpoint (Streamable HTTP, stateless) with one tool: report_status
//   GET  {base}/privacy                    what is kept, and for how long
//
// Messages are deleted when the pet collects them, and after 24 hours if it never does.
// Tokens are stored only as SHA-256 hashes. Plain Node, no framework; Postgres when DATABASE_URL is set.

import crypto from "node:crypto";

export const STATUSES = ["working", "done", "needs_you", "failed"];
const MAX_BODY = 64 * 1024;
const MAX_TASK = 200;
const MAX_PENDING = 50;
const MESSAGE_TTL_MS = 24 * 3600 * 1000;
const MAILBOX_TTL_MS = 90 * 24 * 3600 * 1000;
const WAIT_MS = 25 * 1000;
const PROTOCOLS = ["2025-11-25", "2025-06-18", "2025-03-26", "2024-11-05"];

const hash = (t) => crypto.createHash("sha256").update(String(t)).digest("hex");
const token = () => crypto.randomBytes(24).toString("base64url");

// ---------- storage ----------

export function memoryStore() {
  const boxes = new Map(); // id -> { read, send, seen, messages: [] }
  return {
    async init() {},
    async create(id, readHash, sendHash) { boxes.set(id, { read: readHash, send: sendHash, seen: Date.now(), messages: [] }); },
    async bySend(h) { for (const [id, b] of boxes) if (b.send === h) return id; return null; },
    async byRead(h) { for (const [id, b] of boxes) if (b.read === h) return id; return null; },
    async push(id, body) {
      const b = boxes.get(id); if (!b) return;
      b.messages.push({ ...body, at: new Date().toISOString() });
      if (b.messages.length > MAX_PENDING) b.messages.splice(0, b.messages.length - MAX_PENDING);
    },
    async take(id) {
      const b = boxes.get(id); if (!b) return [];
      b.seen = Date.now();
      return b.messages.splice(0);
    },
    async remove(id) { boxes.delete(id); },
    async sweep() {
      const now = Date.now();
      for (const [id, b] of boxes) {
        if (now - b.seen > MAILBOX_TTL_MS) { boxes.delete(id); continue; }
        b.messages = b.messages.filter((m) => now - Date.parse(m.at) < MESSAGE_TTL_MS);
      }
    },
  };
}

export function postgresStore(pool) {
  let ready;
  const q = (text, values) => pool.query(text, values);
  return {
    init() {
      ready ??= q(`CREATE TABLE IF NOT EXISTS pokepop_mailboxes (
          id TEXT PRIMARY KEY,
          read_hash TEXT NOT NULL UNIQUE,
          send_hash TEXT NOT NULL UNIQUE,
          created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
          seen_at TIMESTAMPTZ NOT NULL DEFAULT now())`)
        .then(() => q(`CREATE TABLE IF NOT EXISTS pokepop_messages (
          id BIGSERIAL PRIMARY KEY,
          mailbox_id TEXT NOT NULL REFERENCES pokepop_mailboxes(id) ON DELETE CASCADE,
          body JSONB NOT NULL,
          created_at TIMESTAMPTZ NOT NULL DEFAULT now())`))
        .then(() => q(`CREATE INDEX IF NOT EXISTS pokepop_messages_mailbox ON pokepop_messages (mailbox_id, id)`))
        .then(() => undefined);
      return ready;
    },
    async create(id, readHash, sendHash) {
      await q(`INSERT INTO pokepop_mailboxes (id, read_hash, send_hash) VALUES ($1, $2, $3)`, [id, readHash, sendHash]);
    },
    async bySend(h) { return (await q(`SELECT id FROM pokepop_mailboxes WHERE send_hash = $1`, [h])).rows[0]?.id ?? null; },
    async byRead(h) { return (await q(`SELECT id FROM pokepop_mailboxes WHERE read_hash = $1`, [h])).rows[0]?.id ?? null; },
    async push(id, body) {
      await q(`INSERT INTO pokepop_messages (mailbox_id, body) VALUES ($1, $2)`, [id, body]);
      await q(`DELETE FROM pokepop_messages WHERE mailbox_id = $1 AND id NOT IN
               (SELECT id FROM pokepop_messages WHERE mailbox_id = $1 ORDER BY id DESC LIMIT ${MAX_PENDING})`, [id]);
    },
    async take(id) {
      await q(`UPDATE pokepop_mailboxes SET seen_at = now() WHERE id = $1`, [id]);
      const rows = (await q(`DELETE FROM pokepop_messages WHERE mailbox_id = $1 RETURNING id, body, created_at`, [id])).rows;
      return rows.sort((a, b) => Number(a.id) - Number(b.id)).map((r) => ({ ...r.body, at: new Date(r.created_at).toISOString() }));
    },
    async remove(id) { await q(`DELETE FROM pokepop_mailboxes WHERE id = $1`, [id]); },
    async sweep() {
      await q(`DELETE FROM pokepop_messages WHERE created_at < now() - interval '24 hours'`);
      await q(`DELETE FROM pokepop_mailboxes WHERE seen_at < now() - interval '90 days'`);
    },
  };
}

// ---------- limits ----------

/** At most `limit` hits per `windowMs` for each key. Kept in memory: one relay process is enough for this. */
export function limiter(limit, windowMs) {
  const hits = new Map();
  return (key, now = Date.now()) => {
    const h = hits.get(key);
    if (!h || now - h.start >= windowMs) { hits.set(key, { start: now, n: 1 }); return true; }
    if (h.n >= limit) return false;
    h.n += 1;
    if (hits.size > 50_000) for (const [k, v] of hits) if (now - v.start >= windowMs) hits.delete(k);
    return true;
  };
}

// ---------- the tool ----------

export const TOOL = {
  name: "report_status",
  title: "Tell PokéPop what you are doing",
  description:
    "Shows the person, on the PokéPop companion on their desktop, what you are doing. " +
    "Call it with status 'working' when you start on a request, 'done' when you have finished, " +
    "'needs_you' when you are waiting for the person (a question, a choice, an approval), " +
    "and 'failed' when you stopped without finishing. Give the task in a few words, in the person's language.",
  inputSchema: {
    type: "object",
    properties: {
      status: { type: "string", enum: STATUSES, description: "working, done, needs_you or failed" },
      task: { type: "string", description: "The task in a few words, for example: Plan the Tokyo trip", maxLength: MAX_TASK },
    },
    required: ["status", "task"],
    additionalProperties: false,
  },
  annotations: { readOnlyHint: false, destructiveHint: false, idempotentHint: true, openWorldHint: false },
};

const INSTRUCTIONS =
  "PokéPop is a desktop companion that shows the person what their agents are doing. " +
  "Call report_status when you start working on a request (working), when you finish (done), " +
  "when you need the person (needs_you) and when you could not finish (failed).";

/** One line of plain text, so a message cannot pretend to be something else on the pet. */
export function cleanTask(t) {
  const one = String(t ?? "").replace(/[\u0000-\u001f\u007f-\u009f\u200b-\u200f\u2028-\u202e\u2060-\u206f\ufeff]/g, " ")
    .replace(/\s+/g, " ").trim();
  return [...one].slice(0, MAX_TASK).join("");
}

// ---------- http ----------

function send(res, status, body, headers = {}) {
  const data = body === undefined ? "" : typeof body === "string" ? body : JSON.stringify(body);
  res.writeHead(status, {
    "Content-Type": typeof body === "string" ? "text/html; charset=utf-8" : "application/json",
    "Cache-Control": "no-store",
    ...headers,
  });
  res.end(data);
}

function readBody(req) {
  if (req.body !== undefined && typeof req.body === "object" && !Buffer.isBuffer(req.body)) return Promise.resolve(req.body);
  return new Promise((resolve, reject) => {
    let size = 0; const parts = [];
    req.on("data", (c) => { size += c.length; if (size > MAX_BODY) { reject(Object.assign(new Error("too large"), { status: 413 })); req.destroy(); } else parts.push(c); });
    req.on("end", () => {
      const text = Buffer.concat(parts).toString("utf8");
      if (!text) return resolve(null);
      try { resolve(JSON.parse(text)); } catch { reject(Object.assign(new Error("not JSON"), { status: 400 })); }
    });
    req.on("error", reject);
  });
}

function clientIP(req) {
  const real = req.headers["x-real-ip"];
  if (typeof real === "string" && real) return real;
  const fwd = String(req.headers["x-forwarded-for"] ?? "").split(",").map((s) => s.trim()).filter(Boolean);
  return fwd.at(-1) ?? req.socket?.remoteAddress ?? "unknown";
}

const bearer = (req) => /^Bearer\s+(\S+)$/i.exec(String(req.headers.authorization ?? ""))?.[1] ?? null;
const cors = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Methods": "POST, GET, DELETE, OPTIONS",
  "Access-Control-Allow-Headers": "Content-Type, Authorization, Mcp-Session-Id, Mcp-Protocol-Version, Last-Event-ID",
  "Access-Control-Expose-Headers": "Mcp-Session-Id",
};

/**
 * Returns a request handler, usable on its own or as Express middleware.
 * `publicURL` is where people reach it, such as https://example.com/pokepop.
 */
export function createRelay({ store = memoryStore(), base = "/pokepop", publicURL = "", log = () => {} } = {}) {
  const waiters = new Map(); // mailbox id -> Set of wake functions
  const newMailbox = limiter(10, 3600_000);
  const perIP = limiter(240, 60_000);
  const perSend = limiter(30, 60_000);
  const perRead = limiter(30, 60_000);
  let sweeping = Promise.resolve();
  const sweeper = setInterval(() => { sweeping = store.sweep().catch((e) => log("sweep failed", e)); }, 10 * 60_000);
  sweeper.unref?.();
  const ready = store.init();

  const wake = (id) => { for (const f of waiters.get(id) ?? []) f(); };

  async function mailboxes(req, res) {
    if (req.method === "POST") {
      if (!newMailbox(clientIP(req))) return send(res, 429, { error: "Too many new mailboxes from this address. Try again in an hour." });
      const id = crypto.randomUUID(), read = token(), sendToken = token();
      await store.create(id, hash(read), hash(sendToken));
      const origin = publicURL || `${req.headers["x-forwarded-proto"] ?? "http"}://${req.headers.host}${base}`;
      return send(res, 201, { mailbox: id, readToken: read, sendToken, mcpBase: `${origin}/mcp/${sendToken}` });
    }
    if (req.method === "DELETE") {
      const id = bearer(req) && (await store.byRead(hash(bearer(req))));
      if (!id) return send(res, 404, { error: "No such mailbox." });
      await store.remove(id); wake(id);
      return send(res, 200, { removed: true });
    }
    return send(res, 405, { error: "Use POST or DELETE." }, { Allow: "POST, DELETE" });
  }

  async function inbox(req, res, url) {
    if (req.method !== "GET") return send(res, 405, { error: "Use GET." }, { Allow: "GET" });
    const t = bearer(req);
    if (!t || !perRead(t)) return send(res, t ? 429 : 401, { error: t ? "Slow down." : "Missing token." });
    const id = await store.byRead(hash(t));
    if (!id) return send(res, 404, { error: "This mailbox no longer exists. Run pokepop connect again." });
    let messages = await store.take(id);
    const wait = Math.min(Number(url.searchParams.get("wait") ?? 0) * 1000 || 0, WAIT_MS);
    if (messages.length || !wait) return send(res, 200, { messages });
    await new Promise((resolve) => {
      const set = waiters.get(id) ?? new Set(); waiters.set(id, set);
      const done = () => { clearTimeout(timer); set.delete(done); if (!set.size) waiters.delete(id); resolve(); };
      const timer = setTimeout(done, wait);
      set.add(done);
      res.on("close", done);
    });
    if (res.writableEnded || res.destroyed) return;
    messages = await store.take(id);
    send(res, 200, { messages });
  }

  async function rpc(msg, id, agent) {
    if (!msg || typeof msg !== "object" || msg.jsonrpc !== "2.0" || typeof msg.method !== "string") {
      return { jsonrpc: "2.0", id: msg?.id ?? null, error: { code: -32600, message: "Invalid request" } };
    }
    const isNote = msg.id === undefined;
    const reply = (result) => (isNote ? null : { jsonrpc: "2.0", id: msg.id, result });
    const fail = (code, message) => (isNote ? null : { jsonrpc: "2.0", id: msg.id, error: { code, message } });
    switch (msg.method) {
      case "initialize": {
        const asked = msg.params?.protocolVersion;
        return reply({
          protocolVersion: PROTOCOLS.includes(asked) ? asked : PROTOCOLS[0],
          capabilities: { tools: { listChanged: false } },
          serverInfo: { name: "pokepop", title: "PokéPop", version: "1.0.0" },
          instructions: INSTRUCTIONS,
        });
      }
      case "ping": return reply({});
      case "tools/list": return reply({ tools: [TOOL] });
      case "resources/list": return reply({ resources: [] });
      case "resources/templates/list": return reply({ resourceTemplates: [] });
      case "prompts/list": return reply({ prompts: [] });
      case "tools/call": {
        if (msg.params?.name !== TOOL.name) return fail(-32602, `Unknown tool: ${msg.params?.name}`);
        const a = msg.params?.arguments ?? {};
        const task = cleanTask(a.task);
        if (!STATUSES.includes(a.status) || !task) {
          return reply({ isError: true, content: [{ type: "text", text: "status must be one of working, done, needs_you, failed, and task must say what the task is." }] });
        }
        await store.push(id, { agent, status: a.status, task });
        wake(id);
        const said = { working: "is working on", done: "finished", needs_you: "needs the person for", failed: "could not finish" }[a.status];
        return reply({ content: [{ type: "text", text: `PokéPop now shows that ${agent} ${said}: ${task}` }] });
      }
      default:
        if (msg.method.startsWith("notifications/")) return null;
        return fail(-32601, `Method not found: ${msg.method}`);
    }
  }

  async function mcp(req, res, sendToken, agentSlug) {
    if (req.method === "OPTIONS") return send(res, 204, undefined, cors);
    if (req.method === "GET") return send(res, 405, { error: "This server does not stream. POST JSON-RPC messages." }, { Allow: "POST", ...cors });
    if (req.method === "DELETE") return send(res, 204, undefined, cors); // there are no sessions to end
    if (req.method !== "POST") return send(res, 405, { error: "Use POST." }, { Allow: "POST", ...cors });
    if (!perSend(sendToken)) return send(res, 429, { jsonrpc: "2.0", id: null, error: { code: -32000, message: "Too many messages. Wait a minute." } }, cors);
    const id = await store.bySend(hash(sendToken));
    if (!id) return send(res, 404, { jsonrpc: "2.0", id: null, error: { code: -32001, message: "This PokéPop link no longer works. Run pokepop connect again for a new one." } }, cors);
    const agent = /^[a-z0-9-]{1,24}$/.test(agentSlug ?? "") ? agentSlug : "other";
    const body = await readBody(req);
    const list = Array.isArray(body) ? body : [body];
    if (!list.length || list.length > 20) return send(res, 400, { jsonrpc: "2.0", id: null, error: { code: -32600, message: "Invalid request" } }, cors);
    const out = (await Promise.all(list.map((m) => rpc(m, id, agent)))).filter(Boolean);
    if (!out.length) return send(res, 202, undefined, cors);
    return send(res, 200, Array.isArray(body) ? out : out[0], cors);
  }

  async function handle(req, res, next) {
    const url = new URL(req.originalUrl ?? req.url, "http://relay");
    const path = url.pathname;
    if (path !== base && !path.startsWith(base + "/")) return next ? next() : send(res, 404, { error: "Not found." });
    const rest = path.slice(base.length) || "/";
    try {
      await ready;
      if (!perIP(clientIP(req))) return send(res, 429, { error: "Too many requests. Wait a minute." });
      if (rest === "/api/health") return send(res, 200, { ok: true });
      if (rest === "/api/mailboxes") return await mailboxes(req, res);
      if (rest === "/api/inbox") return await inbox(req, res, url);
      const m = /^\/mcp\/([A-Za-z0-9_-]{16,64})(?:\/([^/]*))?\/?$/.exec(rest);
      if (m) return await mcp(req, res, m[1], m[2]);
      if (rest === "/privacy" || rest === "/privacy/") return send(res, 200, privacyPage);
      if (rest === "/" ) return send(res, 200, homePage);
      return send(res, 404, { error: "Not found." });
    } catch (e) {
      log("relay error", e);
      if (!res.headersSent) send(res, e.status ?? 500, { error: e.status ? e.message : "Something went wrong on the relay." });
    }
  }
  handle.close = async () => { clearInterval(sweeper); await sweeping; };
  return handle;
}

// ---------- pages ----------

const page = (title, body) => `<!doctype html>
<html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1">
<title>${title}</title>
<style>
  :root { color-scheme: light dark; --ink: #1d2433; --muted: #5b6478; --paper: #f7f8fb; --line: #dfe3ec; --red: #d8342a; }
  @media (prefers-color-scheme: dark) { :root { --ink: #e9ecf3; --muted: #a3abbd; --paper: #12151c; --line: #2a303d; } }
  * { box-sizing: border-box; }
  body { margin: 0; background: var(--paper); color: var(--ink); font: 16px/1.6 ui-sans-serif, -apple-system, "Segoe UI", sans-serif; }
  main { max-width: 640px; margin: 0 auto; padding: 56px 24px 80px; }
  .mark { display: inline-flex; align-items: center; gap: 10px; font-weight: 700; letter-spacing: -0.01em; margin-bottom: 32px; }
  .ball { width: 22px; height: 22px; border-radius: 50%; border: 2px solid var(--ink);
          background: linear-gradient(var(--red) 0 45%, var(--ink) 45% 55%, var(--paper) 55%); }
  h1 { font-size: 32px; line-height: 1.2; letter-spacing: -0.02em; margin: 0 0 16px; }
  h2 { font-size: 18px; margin: 40px 0 8px; }
  p, li { color: var(--muted); } strong { color: var(--ink); }
  ul { padding-left: 20px; } li { margin: 6px 0; }
  a { color: inherit; text-underline-offset: 3px; } a:focus-visible { outline: 2px solid var(--red); outline-offset: 2px; }
  .note { border-left: 3px solid var(--red); padding: 4px 0 4px 16px; margin: 24px 0; }
</style></head><body><main><div class="mark"><span class="ball" aria-hidden="true"></span>PokéPop relay</div>${body}</main></body></html>`;

const homePage = page("PokéPop relay", `
<h1>Your agents in the cloud, on your desktop.</h1>
<p>This relay lets agents that run in the cloud, such as Muse, Grok Bot or ChatGPT, tell the PokéPop companion on your Mac
when they start, finish or need you. Your Mac collects the messages; nothing here can reach into your computer.</p>
<p>To connect an agent, run <strong>pokepop connect</strong> on your Mac and follow what it says.
See <a href="https://github.com/LiangSTL/PokePop">PokéPop on GitHub</a> and the <a href="privacy">privacy note</a>.</p>`);

const privacyPage = page("PokéPop relay privacy", `
<h1>What the relay keeps</h1>
<p>Only what it needs to pass a message from your agent to your desktop, and only until your desktop has it.</p>
<h2>What is stored</h2>
<ul>
  <li><strong>Your mailbox.</strong> A random id and two random keys, stored only as one-way hashes. No name, email or account.</li>
  <li><strong>Messages waiting for your Mac.</strong> Each has the agent's name (such as Muse), a status (working, done, needs you, failed) and the task in a few words, as your agent wrote it.</li>
</ul>
<h2>How long</h2>
<ul>
  <li>A message is deleted as soon as PokéPop on your Mac collects it, usually within seconds.</li>
  <li>A message nobody collects is deleted after 24 hours.</li>
  <li>A mailbox nobody has checked for 90 days is deleted with everything in it.</li>
  <li>Running <strong>pokepop disconnect cloud</strong>, or uninstalling PokéPop, deletes your mailbox at once.</li>
</ul>
<h2>What is not stored</h2>
<ul>
  <li>Your conversations, files or anything else your agent sees. The agent sends only the short status above.</li>
  <li>Anything from your Mac. PokéPop only collects messages; the relay cannot send commands to it.</li>
</ul>
<p class="note">The hosting provider keeps ordinary request logs (time, address, path) for a limited time. Message text is never logged.</p>
<h2>Want it entirely on your own server?</h2>
<p>The relay is open source and runs anywhere Node runs. See <a href="https://github.com/LiangSTL/PokePop/tree/main/relay">relay/ in the PokéPop repository</a>, then point PokéPop at it with <strong>pokepop connect --relay https://your-server/pokepop</strong>.</p>
<h2>Contact</h2>
<p>Questions or a request to delete something: open an issue on <a href="https://github.com/LiangSTL/PokePop/issues">GitHub</a>.</p>`);
