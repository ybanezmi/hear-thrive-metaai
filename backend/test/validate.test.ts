import { describe, expect, it } from "vitest";
import { validateSimplification } from "../src/simplify/validate";

const source = "Your appointment with Dr. Santos is on Tuesday at 3:30. Don't eat anything after 8.";

const good = {
  simplified: "You see Dr. Santos on Tuesday at 3:30. Do not eat after 8.",
  keyPoints: ["Appointment Tuesday 3:30", "No food after 8"],
  preservedTerms: ["Dr. Santos", "Tuesday", "3:30"],
};

// Same cases as ios/HearThriveTests/ReplyOptionsTests.swift.
describe("suggested replies", () => {
  const replySource = "Can you come on Tuesday at 3:30?";
  const output = { simplified: "Come Tuesday at 3:30?", keyPoints: [], preservedTerms: ["Tuesday", "3:30"] };
  const checked = (suggestedReplies: unknown) => {
    const result = validateSimplification(replySource, { ...output, suggestedReplies });
    expect(result.ok).toBe(true);
    return result.ok ? result.value.suggestedReplies : undefined;
  };

  it("keeps replies that pass the checks, trimmed", () => {
    expect(checked(["Tuesday at 3:30 is fine", " Another day, please "])).toEqual(["Tuesday at 3:30 is fine", "Another day, please"]);
  });

  it("drops every reply when any fails, and still returns the simpler words", () => {
    expect(checked(["Yes, at 4:00", "Another day"])).toBeUndefined(); // a time that wasn't said
    expect(checked(["a".repeat(61)])).toBeUndefined(); // too long
    expect(checked(["A", "B", "C", "D"])).toBeUndefined(); // too many
    expect(checked(["yes"])).toBeUndefined(); // repeats a fixed reply
    expect(checked(["oo"])).toBeUndefined(); // in either language
    expect(checked(["Pwede usbon?"])).toBeUndefined();
    expect(checked(["Fine", "fine"])).toBeUndefined(); // repeats each other
    expect(checked([" "])).toBeUndefined();
    expect(checked(["Fine", 3])).toBeUndefined();
    expect(checked("Fine")).toBeUndefined();
  });

  it("leaves the field out when there are none", () => {
    expect(validateSimplification(replySource, { ...output, suggestedReplies: [] })).toEqual({ ok: true, value: output });
  });
});

describe("validateSimplification", () => {
  it("accepts output that preserves terms, numbers and negation", () => {
    const result = validateSimplification(source, good);
    expect(result).toEqual({ ok: true, value: good });
  });

  it("rejects output that is not the expected shape", () => {
    const result = validateSimplification(source, { simplified: 42 });
    expect(result.ok).toBe(false);
  });

  it("rejects a preserved term that is not in the source", () => {
    const result = validateSimplification(source, { ...good, preservedTerms: ["Dr. Reyes"] });
    expect(result).toMatchObject({ ok: false, reasons: [expect.stringContaining("Dr. Reyes")] });
  });

  it("rejects a preserved term missing from the simplified text", () => {
    const result = validateSimplification(source, {
      ...good,
      simplified: "You see the doctor on Tuesday at 3:30. Do not eat after 8.",
    });
    expect(result).toMatchObject({ ok: false, reasons: [expect.stringContaining("Dr. Santos")] });
  });

  it("treats curly and straight apostrophes as the same in preserved terms", () => {
    const output = (simplified: string, term: string) => ({ simplified, keyPoints: [], preservedTerms: [term] });
    expect(validateSimplification("We meet at Lola’s place.", output("We meet at Lola's place.", "Lola’s")).ok).toBe(true);
    expect(validateSimplification("We meet at Lola's place.", output("We meet at Lola’s place.", "Lola's")).ok).toBe(true);
    expect(validateSimplification("We meet at Lola’s place.", output("We meet at home.", "Lola's")).ok).toBe(false);
  });

  it("rejects dropped numbers", () => {
    const result = validateSimplification(source, {
      ...good,
      simplified: "You see Dr. Santos on Tuesday at 3:30. Do not eat late.",
    });
    expect(result).toMatchObject({ ok: false, reasons: [expect.stringContaining("8")] });
  });

  it("rejects dropped negation", () => {
    const result = validateSimplification(source, {
      ...good,
      simplified: "You see Dr. Santos on Tuesday at 3:30. Eat after 8.",
    });
    expect(result).toMatchObject({ ok: false, reasons: [expect.stringContaining("negation")] });
  });

  it("rejects a dropped Cebuano negation and accepts it rendered in English", () => {
    const cebuano = "Dili ka mokaon after 8.";
    const empty = { keyPoints: [], preservedTerms: [] };
    expect(validateSimplification(cebuano, { ...empty, simplified: "Eat after 8." })).toMatchObject({
      ok: false,
      reasons: [expect.stringContaining("negation")],
    });
    expect(validateSimplification(cebuano, { ...empty, simplified: "Do not eat after 8." }).ok).toBe(true);
  });

  it("rejects overly long simplified text", () => {
    const result = validateSimplification(source, { ...good, simplified: good.simplified + " x".repeat(400) });
    expect(result.ok).toBe(false);
  });

  it("matches terms case- and whitespace-insensitively", () => {
    const result = validateSimplification(source, {
      ...good,
      simplified: "You see dr.  santos on tuesday at 3:30. Do not eat after 8.",
    });
    expect(result.ok).toBe(true);
  });
});
