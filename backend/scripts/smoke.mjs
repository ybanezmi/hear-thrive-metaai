// Sends the synthetic transcripts in transcripts.json to /simplify and the synthetic sign in read-sign.jpg to /read,
// and prints status and latency. For /read it also prints the call's cost, read from /budget before and after.
// Usage: npm run smoke                        (local `npm run dev`)
//        BASE_URL=https://… APP_TOKEN=… npm run smoke   (deployed Worker)
//        ONLY=read-sign npm run smoke         (one case by name)
// Prints no simplified or copied text, only outcomes, so the output is safe to paste into notes.

import { readFile } from "node:fs/promises";

const baseUrl = process.env.BASE_URL ?? "http://localhost:8787";
const appToken = process.env.APP_TOKEN ?? "local-dev-token";
const headers = { "Content-Type": "application/json", "X-App-Token": appToken };
const transcripts = JSON.parse(await readFile(new URL("./transcripts.json", import.meta.url), "utf8"));
const sign = (await readFile(new URL("./read-sign.jpg", import.meta.url))).toString("base64");

const cases = [
  ...transcripts.map(({ name, transcript }) => ({ name, path: "/simplify", body: { transcript } })),
  // Made-up sign with a name, a date, a time and a negation.
  { name: "read-sign", path: "/read", body: { image: sign } },
].filter(({ name }) => !process.env.ONLY || name === process.env.ONLY);

const spentUsd = async () => {
  try {
    const res = await fetch(`${baseUrl}/budget`, { headers });
    return res.ok ? (await res.json()).spentUsd : null;
  } catch {
    return null;
  }
};

let ok = 0;
for (const { name, path, body } of cases) {
  const before = path === "/read" ? await spentUsd() : null;
  const started = performance.now();
  let outcome;
  try {
    const res = await fetch(`${baseUrl}${path}`, { method: "POST", headers, body: JSON.stringify(body) });
    const json = await res.json();
    outcome = res.ok ? json.status : `HTTP ${res.status} ${json.error ?? ""}`.trim();
    if (json.status === "ok") ok++;
    if (json.status === "ok" && path === "/simplify") outcome += `, ${json.result.suggestedReplies?.length ?? 0} replies`;
    if (json.status === "unsafe") outcome += ` (${json.reasons.join("; ")})`;
  } catch (e) {
    outcome = `failed: ${e.message}`;
  }
  const ms = Math.round(performance.now() - started);
  if (before !== null) {
    const after = await spentUsd();
    if (after !== null) outcome += `, cost $${(after - before).toFixed(4)}`;
  }
  console.log(`${name.padEnd(16)} ${String(ms).padStart(6)} ms  ${outcome}`);
}
console.log(`\n${ok}/${cases.length} ok against ${baseUrl}`);
process.exitCode = ok === cases.length ? 0 : 1;
