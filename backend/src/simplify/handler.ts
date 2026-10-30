import type { Env } from "../env";
import { badRequest, json, tooManyRequests, UpstreamError } from "../http";
import { budgetLeft, chargeBudget } from "../limits";
import type { ReplyLanguage } from "./prompt";
import { requestSimplification } from "./spark";
import { type Simplification, validateSimplification } from "./validate";

const MAX_TRANSCRIPT_CHARS = 4000;

export type SimplifyResponse =
  | { status: "ok"; result: Simplification }
  | { status: "unsafe"; reasons: string[] };

/** POST /simplify: { transcript, replyLanguage? } → validated simplification, or "unsafe" so the app shows the verbatim text. */
export async function handleSimplify(request: Request, env: Env): Promise<Response> {
  const body = (await request.json().catch(() => null)) as { transcript?: unknown; replyLanguage?: unknown } | null;
  const transcript = body?.transcript;
  if (typeof transcript !== "string" || transcript.trim() === "" || transcript.length > MAX_TRANSCRIPT_CHARS) {
    return badRequest(`transcript must be a non-empty string up to ${MAX_TRANSCRIPT_CHARS} chars`);
  }
  // Checked only for valid input, since only those reach Muse Spark.
  if (!(await budgetLeft(env))) return tooManyRequests("daily budget reached");

  try {
    return json(await simplify(transcript, body?.replyLanguage === "cebuano" ? "cebuano" : "english", env));
  } catch (e) {
    if (e instanceof UpstreamError) return json({ error: "upstream", status: e.status }, 502);
    throw e;
  }
}

async function simplify(transcript: string, replyLanguage: ReplyLanguage, env: Env): Promise<SimplifyResponse> {
  const { content, costUsd } = await requestSimplification(transcript, replyLanguage, env);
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
