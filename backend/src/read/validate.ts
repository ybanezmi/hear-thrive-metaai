import { type Simplification, validateSimplification } from "../simplify/validate";
import { SEEN_TEXT_MAX_CHARS } from "./prompt";

export type ReadResult = Simplification & { seenText: string };

export type ReadOutcome =
  | { status: "ok"; result: ReadResult }
  | { status: "no_text" }
  // seenText is included when it passed its own shape check, so the app can still show the copied words.
  | { status: "unsafe"; seenText?: string; reasons: string[] };

/** Pure checks on Muse Spark's /read output. The simpler words are meaning-checked against the copied text. */
export function validateRead(raw: unknown): ReadOutcome {
  if (typeof raw !== "object" || raw === null) return { status: "unsafe", reasons: ["output is not an object"] };
  const { seenText, ...rest } = raw as Record<string, unknown>;
  if (typeof seenText !== "string" || seenText.length > SEEN_TEXT_MAX_CHARS) {
    return { status: "unsafe", reasons: ["seenText is invalid"] };
  }
  if (seenText.trim() === "") return { status: "no_text" };

  const checked = validateSimplification(seenText, rest);
  return checked.ok
    ? { status: "ok", result: { seenText, ...checked.value } }
    : { status: "unsafe", seenText, reasons: checked.reasons };
}
