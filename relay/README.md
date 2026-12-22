# PokePop relay

Lets agents that run in the cloud tell PokePop on someone's Mac what they are doing. Agents call one MCP tool, `report_status`; PokePop on the Mac collects the reports. A report is deleted once collected, or after 24 hours.

PokePop uses `https://liang-song.com/pokepop` unless told otherwise. To run your own:

```sh
cd relay
npm install
PUBLIC_URL=https://your-server.example/pokepop DATABASE_URL=postgres://... npm start
```

Without `DATABASE_URL` it keeps everything in memory, which is fine for one person (reports sent while it restarts are lost). It listens on `PORT` (default 8787) and serves everything under `/pokepop`. Put it behind HTTPS; PokePop refuses plain http except on localhost.

Then, on the Mac:

```sh
pokepop connect muse --relay https://your-server.example/pokepop
```

| Path | Who calls it | What it does |
|---|---|---|
| `POST /pokepop/api/mailboxes` | `pokepop connect` | Makes a mailbox; returns a read key and a send key |
| `GET /pokepop/api/inbox?wait=25` | the companion | Returns and deletes waiting reports; waits up to 25 s for one (`Authorization: Bearer <read key>`) |
| `DELETE /pokepop/api/mailboxes` | `pokepop disconnect cloud` | Deletes the mailbox (`Authorization: Bearer <read key>`) |
| `POST /pokepop/mcp/<send key>/<agent>` | the agent | MCP over Streamable HTTP, stateless, one tool: `report_status` |
| `GET /pokepop/privacy` | people | What is kept, and for how long |

`createRelay()` in `relay.mjs` is also Express middleware, which is how the hosted relay runs it. Tests: `npm test`.
