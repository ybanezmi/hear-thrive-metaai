// Two protocols meet here:
//  1. Our client contract (stable; the iOS app builds against it):
//     - app → Worker: binary frames of raw PCM, 16-bit little-endian, mono, 16 kHz, sent in real time;
//       then the text frame {"type":"end"} when the speaker finishes.
//     - Worker → app: {"type":"ready"} once Meta accepted the session (the app starts the mic after this)
//                     {"type":"transcript","turn":string,"text":string,"final":boolean}
//                     {"type":"error","code":"upstream"|"budget"}
//  2. Meta's realtime ASR protocol (wss://api.meta.ai/v1/asr/realtime), per dev.meta.ai/docs/speech-to-text and the
//     Voice schemas, checked 2026-10-27:
//     - The first text frame is the handshake, sent within 10 s. The key goes in authorization.accessToken.
//     - The server acknowledges with {"sessionId"}, the only frame without "type". Audio may only follow that.
//     - Events: transcript {transcript, final}, speechStart/speechEnd {turnId}, speechComplete {turnId, transcript},
//       speaker, audioProgress, error {message}. Partial transcripts carry no turn id, so the mapper tracks it.
// TODO(verify): how to end the stream in ENDPOINTING mode. The docs only say the client ends the stream; we close it.

export const CLIENT_SAMPLE_RATE = 16000;
export const CLIENT_BYTES_PER_MS = (CLIENT_SAMPLE_RATE * 2) / 1000;

// Muse Voice Transcribe (dev.meta.ai/docs/pricing-rate-limits, checked 2026-10-27): $0.18 per hour of audio.
const USD_PER_AUDIO_MS = 0.18 / 3_600_000;

export type ClientEvent =
  | { type: "ready" }
  | { type: "transcript"; turn: string; text: string; final: boolean }
  | { type: "error"; code: "upstream" | "budget" };

export function buildHandshake(opts: { apiKey: string; model: string }): string {
  return JSON.stringify({
    authorization: { accessToken: `Bearer ${opts.apiKey}` },
    audioEncoding: "PCM_16KHZ",
    model: opts.model,
    mode: "ENDPOINTING",
    partialMode: "CUMULATIVE",
    emitAudioProgress: false,
    // No languageBias: an English+Tagalog hint made Cebuano-English code-switching worse in testing.
  });
}

export type UpstreamUpdate = {
  /** The handshake was acknowledged, so audio may flow. */
  ready: boolean;
  events: ClientEvent[];
};

/** Maps Meta's realtime messages to client events. Remembers the current turn. Unknown messages are dropped. */
export function createUpstreamMapper(): (raw: string | ArrayBuffer) => UpstreamUpdate {
  let turn = "";
  return (raw) => {
    const none: UpstreamUpdate = { ready: false, events: [] };
    if (typeof raw !== "string") return none;
    let msg: unknown;
    try {
      msg = JSON.parse(raw);
    } catch {
      return none;
    }
    if (typeof msg !== "object" || msg === null) return none;
    const m = msg as Record<string, unknown>;
    const text = typeof m.transcript === "string" ? m.transcript : "";

    switch (m.type) {
      case undefined:
        return { ready: typeof m.sessionId === "string", events: [] };
      case "speechStart":
        turn = String(m.turnId ?? "");
        return none;
      case "transcript":
        return { ready: false, events: [{ type: "transcript", turn, text, final: m.final === true }] };
      case "speechComplete":
        return { ready: false, events: [{ type: "transcript", turn: String(m.turnId ?? turn), text, final: true }] };
      case "error":
        return { ready: false, events: [{ type: "error", code: "upstream" }] };
      default:
        return none;
    }
  };
}

/** Text frames from the app are control messages; only "end" exists. */
export function parseClientControl(raw: string): "end" | null {
  try {
    return (JSON.parse(raw) as { type?: unknown }).type === "end" ? "end" : null;
  } catch {
    return null;
  }
}

/** Cost of audio sent to Meta. Meta bills processed audio, which is never more than what we sent. */
export function sttCostUsd(audioMs: number): number {
  return Math.max(0, audioMs) * USD_PER_AUDIO_MS;
}
