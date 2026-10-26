# HearThrive backend (Cloudflare Worker)

Keeps the Meta API key off the device. Project-wide brief and shared rules are in `../CLAUDE.md`.

## Development

- **Setup:** `npm install`, then `cp .dev.vars.example .dev.vars` and fill in `META_API_KEY`.
- **Run locally:** `npm run dev` (port 8787).
- **Check:** `npm test` and `npm run typecheck`.
- **Deploy secrets:** `npx wrangler secret put META_API_KEY` and `APP_TOKEN`.
- **Network:** The work network blocks `*.meta.ai`. Test real Meta calls from another network or the deployed Worker.

## Coding standards

- **Language:** TypeScript `strict`, ES modules, Cloudflare Workers runtime. Runtime dependencies: none. Dev dependencies: wrangler, vitest, typescript.
- **Structure:** One module per concern: routing (`index.ts`), model calls (`simplify.ts`), STT proxy (`stt.ts`), validation (`validate.ts`). Validation stays pure and has no I/O.
- **Model output:** Every model response is schema-validated and meaning-checked before it leaves the Worker. Invalid output returns `{"status":"unsafe"}`, never raw model text.
- **Errors:** Input errors return 4xx JSON. Upstream failures return 502 JSON. Never return stack traces.
- **Tests:** vitest with a stubbed `fetch`, no real network. Run `npm test` and `npm run typecheck` before every commit.
- **Config:** Non-secret settings go in `wrangler.jsonc` vars. Secrets go only in `.dev.vars` (local) or `wrangler secret`.
- **Logging:** No `console.log` of request bodies, transcripts, model output or headers.
