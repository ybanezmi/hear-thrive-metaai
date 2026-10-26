import { LIMITS, type Simplification, validateSimplification } from "./validate";

// OpenAI-compatible chat completions on the Meta Model API.
// TODO(verify): confirm response_format json_schema shape against dev.meta.ai structured-output docs.
const SCHEMA = {
  type: "object",
  additionalProperties: false,
  required: ["simplified", "keyPoints", "preservedTerms"],
  properties: {
    simplified: { type: "string", maxLength: LIMITS.simplifiedMaxChars },
    keyPoints: { type: "array", maxItems: LIMITS.keyPointsMax, items: { type: "string" } },
    preservedTerms: { type: "array", maxItems: LIMITS.preservedTermsMax, items: { type: "string" } },
  },
} as const;

const SYSTEM_PROMPT = `You help a person with aphasia understand what someone said to them.
Rewrite the transcript in short, plain sentences (one idea per sentence, common words).
Keep the meaning exactly. Never add advice, facts or opinions that are not in the transcript.
Keep every name, number, time, date, place and negation from the transcript.
List those exact strings, copied verbatim from the transcript, in preservedTerms.
keyPoints: at most 5 very short points.`;

export interface SimplifyEnv {
  META_API_KEY: string;
  META_API_BASE: string;
  MUSE_SPARK_MODEL: string;
}

export type SimplifyResponse =
  | { status: "ok"; result: Simplification }
  | { status: "unsafe"; reasons: string[] };

export async function simplify(transcript: string, env: SimplifyEnv): Promise<SimplifyResponse> {
  const res = await fetch(`${env.META_API_BASE}/chat/completions`, {
    method: "POST",
    headers: { Authorization: `Bearer ${env.META_API_KEY}`, "Content-Type": "application/json" },
    body: JSON.stringify({
      model: env.MUSE_SPARK_MODEL,
      reasoning_effort: "low",
      max_tokens: 2000,
      messages: [
        { role: "system", content: SYSTEM_PROMPT },
        { role: "user", content: transcript },
      ],
      response_format: { type: "json_schema", json_schema: { name: "simplification", strict: true, schema: SCHEMA } },
    }),
  });
  if (!res.ok) throw new UpstreamError(res.status);

  const body = (await res.json()) as { choices?: { message?: { content?: string } }[] };
  const content = body.choices?.[0]?.message?.content;
  let parsed: unknown;
  try {
    parsed = JSON.parse(content ?? "");
  } catch {
    return { status: "unsafe", reasons: ["model output is not valid JSON"] };
  }

  const result = validateSimplification(transcript, parsed);
  return result.ok ? { status: "ok", result: result.value } : { status: "unsafe", reasons: result.reasons };
}

export class UpstreamError extends Error {
  constructor(readonly status: number) {
    super(`Meta Model API returned ${status}`);
  }
}
