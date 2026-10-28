import type { Env } from "../env";
import { badRequest, json, tooManyRequests, UpstreamError } from "../http";
import { budgetLeft, chargeBudget } from "../limits";
import { isOutputLanguage, type OutputLanguage } from "../simplify/prompt";
import { requestRead } from "../simplify/spark";
import { READ_SCHEMA, readSystemPrompt } from "./prompt";
import { type ReadOutcome, validateRead } from "./validate";

/** About 1.5 MB of JPEG once decoded. */
export const MAX_IMAGE_BASE64_CHARS = 2_000_000;
// Base64 of a JPEG always starts with "/9j/" (bytes FF D8 FF).
const JPEG_BASE64 = /^\/9j\/[A-Za-z0-9+/]*={0,2}$/;

/**
 * POST /read: { image, language? } → the text Muse Spark copied from the photo plus validated simpler words,
 * "no_text", or "unsafe". image is a base64 JPEG without a data: prefix. The photo is never stored or logged.
 */
export async function handleRead(request: Request, env: Env): Promise<Response> {
  const body = (await request.json().catch(() => null)) as { image?: unknown; language?: unknown } | null;
  const image = body?.image;
  if (typeof image !== "string" || image.length > MAX_IMAGE_BASE64_CHARS || !JPEG_BASE64.test(image)) {
    return badRequest("image must be a base64 JPEG up to about 1.5 MB");
  }
  const language = body?.language ?? "english";
  if (!isOutputLanguage(language)) return badRequest('language must be "english" or "bisaya"');
  if (!(await budgetLeft(env))) return tooManyRequests("daily budget reached");

  try {
    return json(await read(image, language, env));
  } catch (e) {
    if (e instanceof UpstreamError) return json({ error: "upstream", status: e.status }, 502);
    throw e;
  }
}

async function read(image: string, language: OutputLanguage, env: Env): Promise<ReadOutcome> {
  const { content, costUsd } = await requestRead(image, readSystemPrompt(language), READ_SCHEMA, env);
  await chargeBudget(env, costUsd);
  let parsed: unknown;
  try {
    parsed = JSON.parse(content ?? "");
  } catch {
    return { status: "unsafe", reasons: ["model output is not valid JSON"] };
  }
  return validateRead(parsed);
}
