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

export type SparkUsage = {
  prompt_tokens?: number;
  completion_tokens?: number;
  prompt_tokens_details?: { cached_tokens?: number };
};

/** Asks Muse Spark to simplify a transcript. Returns the model's raw JSON text (or null) and what the call cost. */
export async function requestSimplification(
  transcript: string,
  language: OutputLanguage,
  env: Env,
): Promise<{ content: string | null; costUsd: number }> {
  const res = await fetch(`${env.META_API_BASE}/chat/completions`, {
    method: "POST",
    signal: AbortSignal.timeout(TIMEOUT_MS),
    headers: { Authorization: `Bearer ${env.META_API_KEY}`, "Content-Type": "application/json" },
    body: JSON.stringify({
      model: env.MUSE_SPARK_MODEL,
      reasoning_effort: "low",
      max_tokens: MAX_TOKENS,
      messages: [
        { role: "system", content: systemPrompt(language) },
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

  const body = (await res.json()) as { choices?: { message?: { content?: string } }[]; usage?: SparkUsage };
  return { content: body.choices?.[0]?.message?.content ?? null, costUsd: sparkCostUsd(body.usage) };
}

/**
 * Cost of one call from the response's token usage. Reasoning tokens bill as output.
 * Without usage it assumes the worst case, so the budget never under-counts.
 * TODO(verify): completion_tokens includes reasoning tokens, as in the OpenAI format.
 */
export function sparkCostUsd(usage: SparkUsage | undefined): number {
  const prompt = usage?.prompt_tokens;
  const completion = usage?.completion_tokens;
  if (typeof prompt !== "number" || typeof completion !== "number") return WORST_CASE_USD;
  const cached = Math.min(usage?.prompt_tokens_details?.cached_tokens ?? 0, prompt);
  return ((prompt - cached) * PRICE_PER_M.input + cached * PRICE_PER_M.cachedInput + completion * PRICE_PER_M.output) / 1e6;
}
