// Runs the relay on its own: node server.mjs
// PORT (default 8787), DATABASE_URL (optional: Postgres; without it messages live in memory),
// PUBLIC_URL (optional: how people reach it, for example https://example.com/pokepop).
import http from "node:http";
import { createRelay, memoryStore, postgresStore } from "./relay.mjs";

let store = memoryStore();
if (process.env.DATABASE_URL) {
  const { default: pg } = await import("pg");
  store = postgresStore(new pg.Pool({ connectionString: process.env.DATABASE_URL }));
}
const relay = createRelay({ store, publicURL: process.env.PUBLIC_URL ?? "", log: (...a) => console.error(...a) });
const port = Number(process.env.PORT ?? 8787);
http.createServer((req, res) => relay(req, res)).listen(port, () => console.log(`PokePop relay on http://localhost:${port}/pokepop`));
