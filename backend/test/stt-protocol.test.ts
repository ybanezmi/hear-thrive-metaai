import { describe, expect, it } from "vitest";
import { buildHandshake, createUpstreamMapper, parseClientControl } from "../src/stt/protocol";

const msg = (o: unknown) => JSON.stringify(o);

describe("buildHandshake", () => {
  it("puts the key in authorization.accessToken and asks for 16 kHz PCM with endpointing", () => {
    const frame = JSON.parse(buildHandshake({ apiKey: "k", model: "m" }));
    expect(frame).toEqual({
      authorization: { accessToken: "Bearer k" },
      audioEncoding: "PCM_16KHZ",
      model: "m",
      mode: "ENDPOINTING",
      partialMode: "CUMULATIVE",
      emitAudioProgress: false,
    });
  });
});

describe("createUpstreamMapper", () => {
  it("treats the typeless sessionId frame as the handshake acknowledgement", () => {
    const map = createUpstreamMapper();
    expect(map(msg({ sessionId: "s1" }))).toEqual({ ready: true, events: [] });
  });

  it("labels partial transcripts with the turn from speechStart", () => {
    const map = createUpstreamMapper();
    map(msg({ type: "speechStart", turnId: 3, audioProcessedMs: 10 }));
    expect(map(msg({ type: "transcript", transcript: "Kuya, kaon", final: false })).events).toEqual([
      { type: "transcript", turn: "3", text: "Kuya, kaon", final: false },
    ]);
  });

  it("maps speechComplete to the final text of its turn", () => {
    const map = createUpstreamMapper();
    expect(map(msg({ type: "speechComplete", turnId: 4, transcript: "Kuya, kaon ta later?" })).events).toEqual([
      { type: "transcript", turn: "4", text: "Kuya, kaon ta later?", final: true },
    ]);
  });

  it("hides upstream error details from the client", () => {
    const map = createUpstreamMapper();
    expect(map(msg({ type: "error", message: "internal detail", sessionId: "s1" })).events).toEqual([
      { type: "error", code: "upstream" },
    ]);
  });

  it("ignores events the app doesn't need, and anything malformed", () => {
    const map = createUpstreamMapper();
    for (const raw of [msg({ type: "speaker", label: "A" }), msg({ type: "audioProgress" }), "not json", "null", "5", new ArrayBuffer(4)]) {
      expect(map(raw)).toEqual({ ready: false, events: [] });
    }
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
