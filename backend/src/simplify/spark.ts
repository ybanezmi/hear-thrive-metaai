import type { Env } from "../env";
import { UpstreamError } from "../http";
import { type OutputLanguage, SIMPLIFICATION_SCHEMA, systemPrompt } from "./prompt";

// The only place that knows the Muse Spark request and response shape (OpenAI-compatible chat completions).
// TODO(verify): response_format json_schema shape and reasoning_effort against dev.meta.ai docs.

const TIMEOUT_MS = 20_000;
const MAX_TOKENS = 2000;

// Muse Spark 1.3 Standard mode, USD per 1M tokens (dev.meta.ai/docs/pricing-rate-limits, checked 2026-10-27).
const PRICE_PER_M = { input: 1.25, cachedInput: 0.15, output: 4.25 };
// Charged when a response has no usage: a full 4000-char transcript plus prompt, and every output token used.
const WORST_CASE_USD = (4000 * PRICE_PER_M.input + MAX_TOKENS * PRICE_PER_M.output) / 1e6;
// TODO(verify): tokens per image. Assumes up to 6000 input tokens for one photo plus prompt.
const WORST_CASE_IMAGE_USD = (6000 * PRICE_PER_M.input + MAX_TOKENS * PRICE_PER_M.output) / 1e6;

export type SparkUsage = {
  prompt_tokens?: number;
  completion_tokens?: number;
  prompt_tokens_details?: { cached_tokens?: number };
};

export type SparkResult = { content: string | null; costUsd: number };

type UserContent = string | ({ type: "text"; text: string } | { type: "image_url"; image_url: { url: string } })[];

/** Asks Muse Spark to simplify a transcript. Returns the model's raw JSON text (or null) and what the call cost. */
export function requestSimplification(transcript: string, language: OutputLanguage, env: Env): Promise<SparkResult> {
  return chat(systemPrompt(language), transcript, "simplification", SIMPLIFICATION_SCHEMA, WORST_CASE_USD, env);
}

/**
 * Asks Muse Spark to copy the text in a photo and simplify it. jpegBase64 is the photo without a data: prefix.
 * TODO(verify): image input as an OpenAI-style image_url data URL, against dev.meta.ai docs.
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
 * TODO(verify): completion_tokens includes reasoning tokens, as in the OpenAI format.
 */
export function sparkCostUsd(usage: SparkUsage | undefined, worstCaseUsd = WORST_CASE_USD): number {
  const prompt = usage?.prompt_tokens;
  const completion = usage?.completion_tokens;
  if (typeof prompt !== "number" || typeof completion !== "number") return worstCaseUsd;
  const cached = Math.min(usage?.prompt_tokens_details?.cached_tokens ?? 0, prompt);
  return ((prompt - cached) * PRICE_PER_M.input + cached * PRICE_PER_M.cachedInput + completion * PRICE_PER_M.output) / 1e6;
}
