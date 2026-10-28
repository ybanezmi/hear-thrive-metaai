import { languageInstructions, type OutputLanguage, SIMPLIFICATION_SCHEMA } from "../simplify/prompt";
import { LIMITS } from "../simplify/validate";

/** Longest copied text we accept, the same cap as a /simplify transcript. */
export const SEEN_TEXT_MAX_CHARS = 4000;

const READ_PROMPT = `You help a person with aphasia read text they can see, such as a sign, a menu or a letter.
First copy the readable text in the photo into seenText, exactly as written, in reading order. Do not describe the photo.
If there is no readable text, return an empty seenText, an empty simplified and empty lists.
Then rewrite seenText in short, plain sentences (one idea per sentence, common words) in simplified.
Keep the meaning exactly. Never add advice, facts or opinions that are not in seenText.
Keep every name, number, time, date, place, price and negation from seenText.
List those exact strings, copied verbatim from seenText, in preservedTerms.
keyPoints: at most 5 very short points.`;

/** The full system prompt for one /read request. */
export function readSystemPrompt(language: OutputLanguage): string {
  return `${READ_PROMPT}\n${languageInstructions(language, "seenText")}`;
}

/** JSON schema sent as response_format: the copied text plus the /simplify fields. */
export const READ_SCHEMA = {
  type: "object",
  additionalProperties: false,
  required: ["seenText", ...SIMPLIFICATION_SCHEMA.required],
  properties: {
    seenText: { type: "string", maxLength: SEEN_TEXT_MAX_CHARS },
    ...SIMPLIFICATION_SCHEMA.properties,
    // An empty simplified is allowed here: it is how the model says "no text".
    simplified: { type: "string", maxLength: LIMITS.simplifiedMaxChars },
  },
} as const;
