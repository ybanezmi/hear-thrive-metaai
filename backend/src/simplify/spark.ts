import type { Env } from "../env";
import { UpstreamError } from "../http";
import { SIMPLIFICATION_SCHEMA, SYSTEM_PROMPT } from "./prompt";

// The only place that knows the Muse Spark request and response shape (OpenAI-compatible chat completions).
// TODO(verify): model ID, response_format json_schema shape and reasoning_effort against dev.meta.ai docs.

const TIMEOUT_MS = 20_000;

/** Asks Muse Spark to simplify a transcript. Returns the model's raw JSON text, or null if there was none. */
export async function requestSimplification(transcript: string, env: Env): Promise<string | null> {
  const res = await fetch(`${env.META_API_BASE}/chat/completions`, {
    method: "POST",
    signal: AbortSignal.timeout(TIMEOUT_MS),
    headers: { Authorization: `Bearer ${env.META_API_KEY}`, "Content-Type": "application/json" },
    body: JSON.stringify({
      model: env.MUSE_SPARK_MODEL,
      reasoning_effort: "low",
      max_tokens: 2000,
      messages: [
        { role: "system", content: SYSTEM_PROMPT },
        { role: "user", content: transcript },
      ],
      response_format: {
        type: "json_schema",
        json_schema: { name: "simplification", strict: true, schema: SIMPLIFICATION_SCHEMA },
      },
    }),
  }).catch(() => {
    // Timeout or network failure: treat like any other upstream failure.
    throw new UpstreamError(504);
  });
  if (!res.ok) throw new UpstreamError(res.status);

  const body = (await res.json()) as { choices?: { message?: { content?: string } }[] };
  return body.choices?.[0]?.message?.content ?? null;
}
