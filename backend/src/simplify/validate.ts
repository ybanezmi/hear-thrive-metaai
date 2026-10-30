// Deterministic checks on Muse Spark output. The model never gets the final say:
// if any check fails, the app shows the verbatim transcript instead.

export interface Simplification {
  simplified: string;
  keyPoints: string[];
  preservedTerms: string[];
  /** Present only when every suggested reply passed its checks. */
  suggestedReplies?: string[];
}

export type ValidationResult =
  | { ok: true; value: Simplification }
  | { ok: false; reasons: string[] };

export const LIMITS = {
  simplifiedMaxChars: 600,
  keyPointsMax: 5,
  preservedTermsMax: 15,
  itemMaxChars: 120,
  suggestedRepliesMax: 3,
  replyMaxChars: 60,
};

/** Always shown by the app (iOS ReplyOptions.quick, both languages), so a suggestion may not repeat one. */
export const FIXED_REPLIES = ["Yes", "No", "I don't know", "Please say it again", "Oo", "Dili", "Ambot", "Pwede usbon?"];

// English, plus Cebuano (dili, di, wala, ayaw) and Tagalog (hindi, huwag) for mixed-language speech.
const NEGATION = /\b(not|no|never|cannot|none|nothing|nobody|neither|nor|dili|di|wala|ayaw|hindi|huwag)\b|n['’]t\b/i;
const NUMBER = /\d+(?:[:.,]\d+)*/g;

const normalize = (s: string) => s.toLowerCase().replace(/’/g, "'").replace(/\s+/g, " ").trim();
const numbers = (s: string) => new Set(s.match(NUMBER) ?? []);

function isStringArray(v: unknown, max: number): v is string[] {
  return (
    Array.isArray(v) &&
    v.length <= max &&
    v.every((x) => typeof x === "string" && x.trim().length > 0 && x.length <= LIMITS.itemMaxChars)
  );
}

function checkShape(raw: unknown): string[] {
  if (typeof raw !== "object" || raw === null) return ["output is not an object"];
  const o = raw as Record<string, unknown>;
  const reasons: string[] = [];
  if (typeof o.simplified !== "string" || o.simplified.trim() === "") reasons.push("simplified must be a non-empty string");
  else if (o.simplified.length > LIMITS.simplifiedMaxChars) reasons.push("simplified is too long");
  if (!isStringArray(o.keyPoints, LIMITS.keyPointsMax)) reasons.push("keyPoints is invalid");
  if (!isStringArray(o.preservedTerms, LIMITS.preservedTermsMax)) reasons.push("preservedTerms is invalid");
  return reasons;
}

/** Mirrors iOS ReplyOptions.suggested. If any reply fails, none are kept: the simpler words are still fine to show. */
function checkedReplies(source: string, raw: unknown): string[] {
  if (!Array.isArray(raw) || raw.length > LIMITS.suggestedRepliesMax) return [];
  if (!raw.every((r) => typeof r === "string")) return [];
  const replies = raw.map((r: string) => r.trim());
  const sourceNumbers = numbers(source);
  const seen = new Set(FIXED_REPLIES.map((r) => r.toLowerCase()));
  for (const reply of replies) {
    const key = reply.toLowerCase();
    if (reply === "" || reply.length > LIMITS.replyMaxChars || seen.has(key)) return [];
    // A reply may not bring in a number or time that wasn't said.
    if ([...numbers(reply)].some((n) => !sourceNumbers.has(n))) return [];
    seen.add(key);
  }
  return replies;
}

export function validateSimplification(source: string, raw: unknown): ValidationResult {
  const shapeReasons = checkShape(raw);
  if (shapeReasons.length > 0) return { ok: false, reasons: shapeReasons };

  const value = raw as Simplification;
  const src = normalize(source);
  const out = normalize(value.simplified);
  const reasons: string[] = [];

  for (const term of value.preservedTerms) {
    const t = normalize(term);
    if (!src.includes(t)) reasons.push(`preserved term not in source: "${term}"`);
    else if (!out.includes(t)) reasons.push(`preserved term missing from simplified: "${term}"`);
  }

  const outNumbers = numbers(value.simplified);
  for (const n of numbers(source)) {
    if (!outNumbers.has(n)) reasons.push(`number missing from simplified: ${n}`);
  }

  if (NEGATION.test(source) && !NEGATION.test(value.simplified)) {
    reasons.push("source has a negation but simplified does not");
  }

  if (reasons.length > 0) return { ok: false, reasons };

  const { suggestedReplies, ...checked } = value;
  const replies = checkedReplies(source, suggestedReplies);
  return { ok: true, value: replies.length > 0 ? { ...checked, suggestedReplies: replies } : checked };
}
