import { describe, expect, it } from "vitest";
import { buildHandshake, parseClientControl, toClientEvents } from "../src/stt/protocol";

describe("buildHandshake", () => {
  it("carries the key, model and audio format in one JSON frame", () => {
    const frame = JSON.parse(buildHandshake({ apiKey: "k", model: "m" }));
    expect(frame).toMatchObject({
      authorization: "Bearer k",
      model: "m",
      audio: { encoding: "pcm_s16le", sample_rate: 16000, channels: 1 },
    });
  });
});

describe("toClientEvents", () => {
  it("maps a partial transcript", () => {
    const events = toClientEvents(JSON.stringify({ type: "transcript", turn_id: "t1", text: "Your appoint" }));
    expect(events).toEqual([{ type: "transcript", turn: "t1", text: "Your appoint", final: false }]);
  });

  it("maps a completed turn as final", () => {
    const events = toClientEvents(JSON.stringify({ type: "speechComplete", turn_id: "t1", text: "Your appointment is Tuesday." }));
    expect(events).toEqual([{ type: "transcript", turn: "t1", text: "Your appointment is Tuesday.", final: true }]);
  });

  it("hides upstream error details from the client", () => {
    const events = toClientEvents(JSON.stringify({ type: "error", message: "internal detail" }));
    expect(events).toEqual([{ type: "error", code: "upstream" }]);
  });

  it("ignores events the app doesn't need", () => {
    expect(toClientEvents(JSON.stringify({ type: "speechStart" }))).toEqual([]);
  });

  it("ignores non-JSON and binary messages", () => {
    expect(toClientEvents("not json")).toEqual([]);
    expect(toClientEvents(new ArrayBuffer(4))).toEqual([]);
  });
});

describe("parseClientControl", () => {
  it("recognizes the end message", () => {
    expect(parseClientControl(JSON.stringify({ type: "end" }))).toBe("end");
  });

  it("ignores anything else", () => {
    expect(parseClientControl("hello")).toBeNull();
  });
});
