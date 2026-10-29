import { describe, expect, it } from "vitest";
import {
  buildHandshake,
  createAudioMeter,
  createUpstreamMapper,
  describeUpstream,
  END_STREAM_FRAME,
  parseClientControl,
} from "../src/stt/protocol";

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

  it("drops the empty final Meta sends after endStream, so the last turn keeps its text", () => {
    const map = createUpstreamMapper();
    map(msg({ type: "speechStart", turnId: 1, audioProcessedMs: 5000 }));
    expect(map(msg({ type: "speechComplete", turnId: 1, transcript: "Pero dili pa karon." })).events).toEqual([
      { type: "transcript", turn: "1", text: "Pero dili pa karon.", final: true },
    ]);
    expect(map(msg({ type: "transcript", transcript: "", final: true, audioProcessedMs: 9000 })).events).toEqual([]);
    expect(map(msg({ type: "transcript", transcript: " ", final: false })).events).toEqual([]);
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

describe("createAudioMeter", () => {
  it("reports level, peak and clipping as numbers only", () => {
    const meter = createAudioMeter();
    expect(meter.describe()).toBe("no audio");
    meter.add(new Int16Array([16384, -16384, 32767, 0]).buffer);
    expect(meter.describe()).toBe("rms=-4.3dBFS peak=-0.0dBFS clipped=25.00%");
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

describe("END_STREAM_FRAME", () => {
  it("is Meta's endStream control message", () => {
    expect(JSON.parse(END_STREAM_FRAME)).toEqual({ type: "endStream" });
  });
});

describe("describeUpstream", () => {
  it("shows the type, field names, final and turnId", () => {
    expect(describeUpstream(msg({ type: "transcript", transcript: "Kuya, kaon ta", final: true, turnId: 2 }))).toBe(
      "type=transcript keys=final,transcript,turnId,type final=true turnId=2",
    );
  });

  it("never includes transcript text, error messages or session ids", () => {
    const lines = [
      describeUpstream(msg({ type: "speechComplete", turnId: "t-1", transcript: "Dili ko gusto" })),
      describeUpstream(msg({ type: "error", message: "secret detail" })),
      describeUpstream(msg({ sessionId: "sess-123" })),
      describeUpstream(msg({ type: "transcript", turnId: "Dili ko gusto mokaon", transcript: "x" })),
    ];
    for (const line of lines) {
      for (const leak of ["Dili", "gusto", "secret", "sess-123"]) expect(line).not.toContain(leak);
    }
    expect(lines[2]).toBe("type=none keys=sessionId");
  });

  it("labels binary and malformed frames", () => {
    expect(describeUpstream(new ArrayBuffer(2))).toBe("binary");
    expect(describeUpstream("not json")).toBe("malformed");
    expect(describeUpstream("null")).toBe("malformed");
  });
});
