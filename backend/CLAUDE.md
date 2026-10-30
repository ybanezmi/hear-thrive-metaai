# HearThrive backend (Cloudflare Worker)

Keeps the Meta API key off the device. Project-wide brief and shared rules are in `../CLAUDE.md`.

## Structure

```
src/
  index.ts            routing + app-token auth + rate limit only
  env.ts              Worker bindings (vars + secrets)
  http.ts             JSON responses, UpstreamError
  limits.ts           per-IP rate limit + daily USD budget (DailyBudget Durable Object)
  simplify/
    handler.ts        POST /simplify: parse → Muse Spark → validate → ok | unsafe
    spark.ts          the only code that knows the Muse Spark request/response shape
    prompt.ts         system prompt + JSON schema
    validate.ts       pure meaning checks (mirrored in iOS SimplificationValidator)
  read/
    handler.ts        POST /read: parse photo → Muse Spark (image input) → validate → ok | no_text | unsafe
    prompt.ts         read system prompt + JSON schema (reuses the simplify fields)
    validate.ts       pure: seenText shape, then validateSimplification(seenText, …)
  stt/
    proxy.ts          GET /stt WebSocket relay, charges streamed audio to the budget
    protocol.ts       our client contract + the Meta realtime wire format (checked against Meta docs 2026-10-27)
scripts/
  smoke.mjs           runs scripts/transcripts.json against /simplify and read-sign.jpg against /read (all synthetic)
test/                 vitest, stubbed fetch, no network
```

When a Meta API detail is confirmed, the change belongs in `simplify/spark.ts` or `stt/protocol.ts` only.

## API

| Route | Auth | Contract |
| --- | --- | --- |
| `GET /health` | none | `{"status":"ok"}` |
| `POST /simplify` | `X-App-Token` | body `{"transcript": string ≤ 4000, "replyLanguage"?: "english" \| "cebuano"}` (anything else counts as english) → simpler words always in English, `suggestedReplies` in `replyLanguage`: `{"status":"ok","result":{simplified,keyPoints,preservedTerms,suggestedReplies?}}` (`suggestedReplies` only when all of them passed their checks) or `{"status":"unsafe","reasons":[…]}`; 400 bad input, 429 `rate limited` / `daily budget reached`, 502 upstream |
| `POST /read` | `X-App-Token` | body `{"image": base64 JPEG (no data: prefix) ≤ ~1.5 MB}` → `{"status":"ok","result":{seenText,simplified,keyPoints,preservedTerms}}`, `{"status":"no_text"}`, or `{"status":"unsafe","seenText"?,"reasons":[…]}` (`seenText` only when it passed its own shape check, so the app can show the copied words); 400 bad input, 429, 502 upstream. The photo is never stored or logged |
| `GET /stt` (WebSocket) | `X-App-Token` | app sends binary PCM s16le mono 16 kHz in real time, then text `{"type":"end"}`; Worker sends `{"type":"ready"}` once Meta accepted the session, then `{"type":"transcript","turn","text","final"}` or `{"type":"error","code":"upstream"\|"budget"}`; 429 `rate limited` / `daily budget reached` |
| `GET /budget` | `X-App-Token` | `{"day","spentUsd","budgetUsd"}`: today's estimated Meta spend. Numbers only |

**Spend limits** (protect the Meta credits):
- **Rate limit:** 10 requests per 60 s per client IP, across all routes after auth. Set in `wrangler.jsonc` `ratelimits`.
- **Daily budget:** `DAILY_BUDGET_USD` per UTC day, `/simplify`, `/read` and `/stt` together. It's a var in `wrangler.jsonc`.
  - `/simplify` and `/read` are charged from the response's token usage at Muse Spark prices (`simplify/spark.ts`), or the worst case if usage is missing. Failed model calls aren't charged.
  - `/stt` is charged for the audio sent to Meta at $0.18/hour (`stt/protocol.ts`), every 10 s and at the end. A session that runs out of budget gets `{"type":"error","code":"budget"}` and closes.
  - The last call of a day can go over the budget by about one call's cost. A missing or non-numeric budget blocks every call.
  - The prices are copied from Meta's pricing page. Update them in those two files if Meta changes them.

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
  - **One exception, decided 2026-10-28:** an unsafe `/read` may include `seenText`, the text Muse Spark copied from the photo, if it passed its own shape check. It plays the role of the verbatim transcript in Listen, so the app shows it labelled as copied by Muse Spark. The simpler words are never returned when they fail.
- **Errors:** Input errors return 4xx JSON. Upstream failures return 502 JSON, and upstream error details never reach the app. Never return stack traces.
- **Tests:** vitest with a stubbed `fetch`, no real network. Run `npm test` and `npm run typecheck` before every commit.
- **Config:** Non-secret settings go in `wrangler.jsonc` vars. Secrets go only in `.dev.vars` (local) or `wrangler secret`.
- **Logging:** No `console.log` of request bodies, transcripts, model output or headers.
