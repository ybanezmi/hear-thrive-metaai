import type { Env } from "../env";
import { badRequest, json, tooManyRequests, UpstreamError } from "../http";
import { budgetLeft, chargeBudget } from "../limits";
import { isOutputLanguage, type OutputLanguage } from "./prompt";
import { requestSimplification } from "./spark";
import { type Simplification, validateSimplification } from "./validate";

const MAX_TRANSCRIPT_CHARS = 4000;

export type SimplifyResponse =
  | { status: "ok"; result: Simplification }
  | { status: "unsafe"; reasons: string[] };

/**
 * POST /simplify: { transcript, language? } → validated simplification, or "unsafe" so the app shows the verbatim
 * text. language is "english" (default) or "bisaya".
 */
export async function handleSimplify(request: Request, env: Env): Promise<Response> {
  const body = (await request.json().catch(() => null)) as { transcript?: unknown; language?: unknown } | null;
  const transcript = body?.transcript;
  if (typeof transcript !== "string" || transcript.trim() === "" || transcript.length > MAX_TRANSCRIPT_CHARS) {
    return badRequest(`transcript must be a non-empty string up to ${MAX_TRANSCRIPT_CHARS} chars`);
  }
  const language = body?.language ?? "english";
  if (!isOutputLanguage(language)) return badRequest('language must be "english" or "bisaya"');
  // Checked only for valid input, since only those reach Muse Spark.
  if (!(await budgetLeft(env))) return tooManyRequests("daily budget reached");

  try {
    return json(await simplify(transcript, language, env));
  } catch (e) {
    if (e instanceof UpstreamError) return json({ error: "upstream", status: e.status }, 502);
    throw e;
  }
}

async function simplify(transcript: string, language: OutputLanguage, env: Env): Promise<SimplifyResponse> {
  const { content, costUsd } = await requestSimplification(transcript, language, env);
  // Meta bills every answered call, including ones that fail our checks below.
  await chargeBudget(env, costUsd);
  let parsed: unknown;
  try {
    parsed = JSON.parse(content ?? "");
  } catch {
    return { status: "unsafe", reasons: ["model output is not valid JSON"] };
  }
  const result = validateSimplification(transcript, parsed);
  return result.ok ? { status: "ok", result: result.value } : { status: "unsafe", reasons: result.reasons };
}
