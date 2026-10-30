import type { Env } from "../env";
import { UpstreamError } from "../http";
import { LISTEN_SCHEMA, type ReplyLanguage, systemPrompt } from "./prompt";

// The only place that knows the Muse Spark request and response shape (OpenAI-compatible chat completions).
// response_format json_schema, top-level reasoning_effort and image_url data URLs match dev.meta.ai/docs
// (protocols/chat-completions, structured-output, reasoning, image-understanding), checked 2026-10-28.

const TIMEOUT_MS = 20_000;
const MAX_TOKENS = 2000;

// Muse Spark 1.3 Standard mode, USD per 1M tokens (dev.meta.ai/docs/pricing-rate-limits, checked 2026-10-27).
const PRICE_PER_M = { input: 1.25, cachedInput: 0.15, output: 4.25 };
// Charged when a response has no usage: a full 4000-char transcript plus prompt, and every output token used.
const WORST_CASE_USD = (4000 * PRICE_PER_M.input + MAX_TOKENS * PRICE_PER_M.output) / 1e6;
// Image tokens scale with resolution: Meta measured about 1,300-1,500 for a ~1280 px image
// (dev.meta.ai/docs/image-understanding, checked 2026-10-28). The app sends at most 1600 px on the long side.
// A live /read of a 1280x720 sign cost $0.0046 in all (2026-10-28), so 6000 input tokens is a safe upper bound.
const WORST_CASE_IMAGE_USD = (6000 * PRICE_PER_M.input + MAX_TOKENS * PRICE_PER_M.output) / 1e6;

export type SparkUsage = {
  prompt_tokens?: number;
  completion_tokens?: number;
  prompt_tokens_details?: { cached_tokens?: number };
};

export type SparkResult = { content: string | null; costUsd: number };

type UserContent = string | ({ type: "text"; text: string } | { type: "image_url"; image_url: { url: string } })[];

/** Asks Muse Spark to simplify a transcript. Returns the model's raw JSON text (or null) and what the call cost. */
export function requestSimplification(transcript: string, replyLanguage: ReplyLanguage, env: Env): Promise<SparkResult> {
  return chat(systemPrompt(replyLanguage), transcript, "simplification", LISTEN_SCHEMA, WORST_CASE_USD, env);
}

/**
 * Asks Muse Spark to copy the text in a photo and simplify it. jpegBase64 is the photo without a data: prefix.
 * The image goes in the user message as {type: "image_url", image_url: {url: data URL}}, up to 50 MB.
 */
export function requestRead(
  jpegBase64: string,
  system: string,
  schema: object,
  env: Env,
): Promise<SparkResult> {
  const content: UserContent = [
    { type: "text", text: "Read the text in this photo." },
    { type: "image_url", image_url: { url: `data:image/jpeg;base64,${jpegBase64}` } },
  ];
  return chat(system, content, "read", schema, WORST_CASE_IMAGE_USD, env);
}

async function chat(
  system: string,
  user: UserContent,
  schemaName: string,
  schema: object,
  worstCaseUsd: number,
  env: Env,
): Promise<SparkResult> {
  const res = await fetch(`${env.META_API_BASE}/chat/completions`, {
    method: "POST",
    signal: AbortSignal.timeout(TIMEOUT_MS),
    headers: { Authorization: `Bearer ${env.META_API_KEY}`, "Content-Type": "application/json" },
    body: JSON.stringify({
      model: env.MUSE_SPARK_MODEL,
      reasoning_effort: "low",
      max_tokens: MAX_TOKENS,
      messages: [
        { role: "system", content: system },
        { role: "user", content: user },
      ],
      response_format: {
        type: "json_schema",
        json_schema: { name: schemaName, strict: true, schema },
      },
    }),
  }).catch(() => {
    // Timeout or network failure: treat like any other upstream failure.
    throw new UpstreamError(504);
  });
  if (!res.ok) throw new UpstreamError(res.status);

  const body = (await res.json()) as { choices?: { message?: { content?: string } }[]; usage?: SparkUsage };
  return { content: body.choices?.[0]?.message?.content ?? null, costUsd: sparkCostUsd(body.usage, worstCaseUsd) };
}

/**
 * Cost of one call from the response's token usage. Reasoning tokens bill as output.
 * Without usage it assumes the worst case, so the budget never under-counts.
 * completion_tokens includes reasoning tokens: a live call returned 281 with completion_tokens_details.reasoning_tokens
 * 246 (2026-10-29), and dev.meta.ai/docs/reasoning bills them at the output rate.
 */
export function sparkCostUsd(usage: SparkUsage | undefined, worstCaseUsd = WORST_CASE_USD): number {
  const prompt = usage?.prompt_tokens;
  const completion = usage?.completion_tokens;
  if (typeof prompt !== "number" || typeof completion !== "number") return worstCaseUsd;
  const cached = Math.min(usage?.prompt_tokens_details?.cached_tokens ?? 0, prompt);
  return ((prompt - cached) * PRICE_PER_M.input + cached * PRICE_PER_M.cachedInput + completion * PRICE_PER_M.output) / 1e6;
}
