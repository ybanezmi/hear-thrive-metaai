import { FIXED_REPLIES, LIMITS } from "./validate";

/** What the app asks for. Anything else counts as english. */
export type ReplyLanguage = "english" | "cebuano";

const REPLY_LANGUAGE: Record<ReplyLanguage, string> = {
  english: "in English",
  cebuano: `in natural Cebuano, keeping English words where people normally code-switch, like "Kaon ta later"`,
};

/** The system prompt for one /simplify request. Only the replies change language. */
export const systemPrompt = (replyLanguage: ReplyLanguage) => `You help a person with aphasia understand what someone said to them.
Rewrite the transcript in short, plain sentences (one idea per sentence, common words).
Keep the meaning exactly. Never add advice, facts or opinions that are not in the transcript.
Keep every name, number, time, date, place and negation from the transcript.
Write simplified and keyPoints in English.
preservedTerms: only names, numbers, times, dates and places that appear unchanged in both the transcript and simplified, copied verbatim.
Never list negation words in preservedTerms. Never list a word you translated or rewrote in simplified.
keyPoints: at most 5 very short points.
suggestedReplies: up to ${LIMITS.suggestedRepliesMax} short things the person might say back, ${REPLY_LANGUAGE[replyLanguage]}, each at most ${LIMITS.replyMaxChars} characters. They must fit what was said. Never add numbers, times, facts or medical choices that are not in the transcript. Don't offer "${FIXED_REPLIES.join('", "')}": the app always shows those. Use an empty list if nothing fits.`;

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

/** /simplify only: replies belong to a conversation, so /read keeps the schema above. */
export const LISTEN_SCHEMA = {
  ...SIMPLIFICATION_SCHEMA,
  required: [...SIMPLIFICATION_SCHEMA.required, "suggestedReplies"],
  properties: {
    ...SIMPLIFICATION_SCHEMA.properties,
    suggestedReplies: { type: "array", maxItems: LIMITS.suggestedRepliesMax, items: { type: "string", maxLength: LIMITS.replyMaxChars } },
  },
} as const;
