// Sends the synthetic transcripts in transcripts.json to /simplify and prints status and latency.
// Usage: npm run smoke                        (local `npm run dev`)
//        BASE_URL=https://… APP_TOKEN=… npm run smoke   (deployed Worker)
// Prints no simplified text, only outcomes, so the output is safe to paste into notes.

import { readFile } from "node:fs/promises";

const baseUrl = process.env.BASE_URL ?? "http://localhost:8787";
const appToken = process.env.APP_TOKEN ?? "local-dev-token";
const cases = JSON.parse(await readFile(new URL("./transcripts.json", import.meta.url), "utf8"));

let ok = 0;
for (const { name, transcript } of cases) {
  const started = performance.now();
  let outcome;
  try {
    const res = await fetch(`${baseUrl}/simplify`, {
      method: "POST",
      headers: { "Content-Type": "application/json", "X-App-Token": appToken },
      body: JSON.stringify({ transcript }),
    });
    const body = await res.json();
    outcome = res.ok ? body.status : `HTTP ${res.status} ${body.error ?? ""}`.trim();
    if (body.status === "ok") ok++;
    if (body.status === "unsafe") outcome += ` (${body.reasons.join("; ")})`;
  } catch (e) {
    outcome = `failed: ${e.message}`;
  }
  const ms = Math.round(performance.now() - started);
  console.log(`${name.padEnd(16)} ${String(ms).padStart(6)} ms  ${outcome}`);
}
console.log(`\n${ok}/${cases.length} ok against ${baseUrl}`);
process.exitCode = ok === cases.length ? 0 : 1;
