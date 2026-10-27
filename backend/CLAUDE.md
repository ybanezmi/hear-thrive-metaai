# HearThrive backend (Cloudflare Worker)

Keeps the Meta API key off the device. Project-wide brief and shared rules are in `../CLAUDE.md`.

## Structure

```
src/
  index.ts            routing + app-token auth + rate limit only
  env.ts              Worker bindings (vars + secrets)
  http.ts             JSON responses, UpstreamError
  limits.ts           per-IP rate limit + daily /simplify cap (DailyCounter Durable Object)
  simplify/
    handler.ts        POST /simplify: parse → Muse Spark → validate → ok | unsafe
    spark.ts          the only code that knows the Muse Spark request/response shape
    prompt.ts         system prompt + JSON schema
    validate.ts       pure meaning checks (mirrored in iOS SimplificationValidator)
  stt/
    proxy.ts          GET /stt WebSocket relay
    protocol.ts       our client contract + the Meta realtime wire format (all guesses marked TODO(verify))
scripts/
  smoke.mjs           runs scripts/transcripts.json (synthetic) against /simplify
test/                 vitest, stubbed fetch, no network
```

When a Meta API detail is confirmed, the change belongs in `simplify/spark.ts` or `stt/protocol.ts` only.

## API

| Route | Auth | Contract |
| --- | --- | --- |
| `GET /health` | none | `{"status":"ok"}` |
| `POST /simplify` | `X-App-Token` | body `{"transcript": string ≤ 4000}` → `{"status":"ok","result":{simplified,keyPoints,preservedTerms}}` or `{"status":"unsafe","reasons":[…]}`; 400 bad input, 429 `rate limited` / `daily cap reached`, 502 upstream |
| `GET /stt` (WebSocket) | `X-App-Token` | app sends binary PCM s16le mono 16 kHz in real time, then text `{"type":"end"}`; Worker sends `{"type":"transcript","turn","text","final"}` or `{"type":"error","code":"upstream"}`; 429 `rate limited` |

**Spend limits** (protect the Meta credits):
- **Rate limit:** 10 requests per 60 s per client IP, across `/simplify` and `/stt`. Set in `wrangler.jsonc` `ratelimits`.
- **Daily cap:** `DAILY_SIMPLIFY_CAP` valid `/simplify` calls per UTC day, all clients together. It's a var in `wrangler.jsonc`; size it from the per-call cost. A missing or non-numeric cap blocks every call.
- `/stt` has no daily cap yet. It's billed per minute, so the rate limit only caps how often sessions start, not how long they run.

## Development

- **Setup:** `npm install`, then `cp .dev.vars.example .dev.vars` and fill in `META_API_KEY`.
- **Run locally:** `npm run dev` (port 8787). For an iPhone on the same Wi-Fi, run `npm run dev -- --ip 0.0.0.0` and set `BACKEND_BASE_URL` in `ios/Config/Secrets.xcconfig` to the Mac's LAN address.
- **Check:** `npm test` and `npm run typecheck`.
- **Live check:** `npm run smoke` (local), or `BASE_URL=… APP_TOKEN=… npm run smoke` for the deployed Worker. It prints outcomes only, never text.
- **Deploy:** `npx wrangler login`, then `npm run deploy`. Set secrets with `npx wrangler secret put META_API_KEY` and `APP_TOKEN`.
- **Network:** The work network blocks `*.meta.ai`. Test real Meta calls from another network or the deployed Worker.

## Coding standards

- **Language:** TypeScript `strict`, ES modules, Cloudflare Workers runtime. Runtime dependencies: none. Dev dependencies: wrangler, vitest, typescript.
- **Structure:** One folder per feature. Handlers do HTTP only. Meta-specific shapes live in one file per API. Validation and protocol mapping stay pure, with no I/O.
- **Model output:** Every model response is schema-validated and meaning-checked before it leaves the Worker. Invalid output returns `{"status":"unsafe"}`, never raw model text.
- **Errors:** Input errors return 4xx JSON. Upstream failures return 502 JSON, and upstream error details never reach the app. Never return stack traces.
- **Tests:** vitest with a stubbed `fetch`, no real network. Run `npm test` and `npm run typecheck` before every commit.
- **Config:** Non-secret settings go in `wrangler.jsonc` vars. Secrets go only in `.dev.vars` (local) or `wrangler secret`.
- **Logging:** No `console.log` of request bodies, transcripts, model output or headers.
