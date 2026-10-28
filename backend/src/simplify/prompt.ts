import { LIMITS } from "./validate";

export const SYSTEM_PROMPT = `You help a person with aphasia understand what someone said to them.
Rewrite the transcript in short, plain sentences (one idea per sentence, common words).
Keep the meaning exactly. Never add advice, facts or opinions that are not in the transcript.
Keep every name, number, time, date, place and negation from the transcript.
List those exact strings, copied verbatim from the transcript, in preservedTerms.
keyPoints: at most 5 very short points.
Write simplified and keyPoints in English.`;

/** JSON schema sent as response_format. Limits match the deterministic checks in validate.ts. */
export const SIMPLIFICATION_SCHEMA = {
  type: "object",
  additionalProperties: false,
  required: ["simplified", "keyPoints", "preservedTerms"],
  properties: {
    simplified: { type: "string", maxLength: LIMITS.simplifiedMaxChars },
    keyPoints: { type: "array", maxItems: LIMITS.keyPointsMax, items: { type: "string" } },
    preservedTerms: { type: "array", maxItems: LIMITS.preservedTermsMax, items: { type: "string" } },
  },
} as const;
