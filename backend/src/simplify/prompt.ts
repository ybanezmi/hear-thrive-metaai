import { LIMITS } from "./validate";

export const SYSTEM_PROMPT = `You help a person with aphasia understand what someone said to them.
Rewrite the transcript in short, plain sentences (one idea per sentence, common words).
Keep the meaning exactly. Never add advice, facts or opinions that are not in the transcript.
Keep every name, number, time, date, place and negation from the transcript.
List those exact strings, copied verbatim from the transcript, in preservedTerms.
keyPoints: at most 5 very short points.`;

/** The language the simpler words are written in. The user picks it in the app. */
export const OUTPUT_LANGUAGES = ["english", "bisaya"] as const;
export type OutputLanguage = (typeof OUTPUT_LANGUAGES)[number];

export function isOutputLanguage(v: unknown): v is OutputLanguage {
  return typeof v === "string" && (OUTPUT_LANGUAGES as readonly string[]).includes(v);
}

/** Which language to write in. source names the text the words come from ("the transcript", "seenText"). */
export function languageInstructions(language: OutputLanguage, source = "the transcript"): string {
  switch (language) {
    case "english":
      return "Write simplified and keyPoints in English.";
    case "bisaya":
      // The meaning checks compare preservedTerms and numbers verbatim, so those stay exactly as in the source.
      return `Write simplified and keyPoints in Cebuano (Bisaya), the everyday way people speak it, using common English words where Cebuano speakers usually do.
Copy every name, number, time, date and place exactly as it appears in ${source}, even if it is in English (for example "Sa Tuesday, alas 3:30").
Keep every negation, using dili, wala or ayaw as fits.`;
  }
}

/** The full system prompt for one request. */
export function systemPrompt(language: OutputLanguage): string {
  return `${SYSTEM_PROMPT}\n${languageInstructions(language)}`;
}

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
