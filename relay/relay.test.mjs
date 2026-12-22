import assert from "node:assert/strict";
import http from "node:http";
import { test } from "node:test";
import { createRelay, memoryStore, cleanTask, limiter } from "./relay.mjs";

async function start() {
  const relay = createRelay({ store: memoryStore() });
  const server = http.createServer((q, s) => relay(q, s));
  await new Promise((r) => server.listen(0, r));
  const base = `http://127.0.0.1:${server.address().port}/pokepop`;
  return { base, stop: async () => { server.closeAllConnections(); server.close(); await relay.close(); } };
}
const json = async (r) => ({ status: r.status, body: r.status === 202 ? null : await r.json() });
const call = (url, body) => fetch(url, { method: "POST", headers: { "Content-Type": "application/json", Accept: "application/json, text/event-stream" }, body: JSON.stringify(body) }).then(json);

test("an agent's report reaches the pet once, then is gone", async () => {
  const { base, stop } = await start();
  try {
    const box = await fetch(`${base}/api/mailboxes`, { method: "POST" }).then(json);
    assert.equal(box.status, 201);
    const mcp = `${box.body.mcpBase}/muse`;
    const init = await call(mcp, { jsonrpc: "2.0", id: 1, method: "initialize", params: { protocolVersion: "2025-06-18", capabilities: {}, clientInfo: { name: "t", version: "1" } } });
    assert.equal(init.body.result.protocolVersion, "2025-06-18");
    assert.equal((await call(mcp, { jsonrpc: "2.0", method: "notifications/initialized" })).status, 202);
    const tools = await call(mcp, { jsonrpc: "2.0", id: 2, method: "tools/list" });
    assert.equal(tools.body.result.tools[0].name, "report_status");
    const ok = await call(mcp, { jsonrpc: "2.0", id: 3, method: "tools/call", params: { name: "report_status", arguments: { status: "working", task: "Plan the\nTokyo trip" } } });
    assert.equal(ok.body.result.isError, undefined);
    const bad = await call(mcp, { jsonrpc: "2.0", id: 4, method: "tools/call", params: { name: "report_status", arguments: { status: "sleeping", task: "x" } } });
    assert.equal(bad.body.result.isError, true);

    const auth = { headers: { Authorization: `Bearer ${box.body.readToken}` } };
    const first = await fetch(`${base}/api/inbox`, auth).then(json);
    assert.deepEqual(first.body.messages.map(({ at, ...m }) => m), [{ agent: "muse", status: "working", task: "Plan the Tokyo trip" }]);
    assert.deepEqual((await fetch(`${base}/api/inbox`, auth).then(json)).body.messages, []);

    // The send token cannot read, and the read token cannot send.
    assert.equal((await fetch(`${base}/api/inbox`, { headers: { Authorization: `Bearer ${box.body.sendToken}` } })).status, 404);
    assert.equal((await call(`${base}/mcp/${box.body.readToken}/muse`, { jsonrpc: "2.0", id: 1, method: "ping" })).status, 404);

    // A waiting pet hears about a report at once.
    const waiting = fetch(`${base}/api/inbox?wait=20`, auth).then(json);
    await new Promise((r) => setTimeout(r, 100));
    const t0 = Date.now();
    await call(mcp, { jsonrpc: "2.0", id: 5, method: "tools/call", params: { name: "report_status", arguments: { status: "done", task: "Plan the Tokyo trip" } } });
    const woke = await waiting;
    assert.equal(woke.body.messages[0].status, "done");
    assert.ok(Date.now() - t0 < 2000);

    // Disconnecting deletes the mailbox, and the agent's link stops working.
    assert.equal((await fetch(`${base}/api/mailboxes`, { method: "DELETE", ...auth })).status, 200);
    assert.equal((await call(mcp, { jsonrpc: "2.0", id: 6, method: "ping" })).status, 404);
  } finally { await stop(); }
});

test("batches, unknown methods and GET", async () => {
  const { base, stop } = await start();
  try {
    const box = (await fetch(`${base}/api/mailboxes`, { method: "POST" }).then(json)).body;
    const mcp = `${box.mcpBase}/grokbot`;
    const r = await call(mcp, [{ jsonrpc: "2.0", id: 1, method: "ping" }, { jsonrpc: "2.0", method: "notifications/initialized" }, { jsonrpc: "2.0", id: 2, method: "nope" }]);
    assert.equal(r.body.length, 2);
    assert.equal(r.body[1].error.code, -32601);
    assert.equal((await fetch(mcp)).status, 405);
    assert.equal((await fetch(`${base}/privacy`)).status, 200);
  } finally { await stop(); }
});

test("task text is one plain line", () => {
  assert.equal(cleanTask("a\u202eb\n\tc  d"), "a b c d");
  assert.equal([...cleanTask("x".repeat(500))].length, 200);
});

test("limits", () => {
  const allow = limiter(2, 1000);
  assert.deepEqual([allow("a", 0), allow("a", 1), allow("a", 2), allow("b", 2), allow("a", 1000)], [true, true, false, true, true]);
});
