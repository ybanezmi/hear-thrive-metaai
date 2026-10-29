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
//       speaker, audioProgress, error {message}. Every event also carries audioProcessedMs.
//     - The client ends the stream with the text frame {"type":"endStream"}. Per Meta's cookbook (meta-model-cookbook
//       06_muse_voice/01_voice_api_fundamentals/utils.py), checked 2026-10-28.
//  Seen on real ENDPOINTING sessions through the deployed Worker (2026-10-29):
//     - One turn is speechStart {turnId} → transcript final:false (cumulative, no turnId) … → speechEnd and
//       speechComplete {turnId, transcript} together. speechComplete is the turn's only final, and it arrived before
//       the next speechStart.
//     - After endStream, Meta completes an open turn with speechComplete, then sends one transcript final:true with
//       an empty transcript and closes with 1000. The mapper drops empty transcripts, so that never blanks a turn.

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
        // Meta's closing transcript after endStream is empty; forwarding it would replace the last turn with "".
        if (text.trim() === "") return none;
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

/** Tells Meta the audio is over. Meta then finishes the last turn and closes the socket. */
export const END_STREAM_FRAME = JSON.stringify({ type: "endStream" });

/**
 * One line describing a Meta message for the debug log: its type, the names of its fields, and only the
 * values that carry no speech (final, turnId). Never the transcript, error message or session id.
 */
export function describeUpstream(raw: string | ArrayBuffer): string {
  if (typeof raw !== "string") return "binary";
  let msg: unknown;
  try {
    msg = JSON.parse(raw);
  } catch {
    return "malformed";
  }
  if (typeof msg !== "object" || msg === null) return "malformed";
  const m = msg as Record<string, unknown>;
  const parts = [`type=${typeof m.type === "string" ? m.type : "none"}`, `keys=${Object.keys(m).sort().join(",")}`];
  if (typeof m.final === "boolean") parts.push(`final=${m.final}`);
  if (typeof m.turnId === "number" || (typeof m.turnId === "string" && /^[\w-]{1,40}$/.test(m.turnId))) {
    parts.push(`turnId=${m.turnId}`);
  }
  return parts.join(" ");
}

/** Running level of the app's PCM for the debug log: numbers only, never the audio itself. */
export function createAudioMeter() {
  let samples = 0;
  let sumSquares = 0;
  let peak = 0;
  let clipped = 0;
  return {
    add(chunk: ArrayBuffer) {
      const pcm = new Int16Array(chunk, 0, Math.floor(chunk.byteLength / 2));
      for (const s of pcm) {
        const a = Math.abs(s);
        sumSquares += s * s;
        if (a > peak) peak = a;
        if (a >= 32767) clipped++;
      }
      samples += pcm.length;
    },
    /** For example "rms=-24.1dBFS peak=-3.2dBFS clipped=0.00%". */
    describe(): string {
      if (samples === 0) return "no audio";
      const db = (v: number) => (v > 0 ? (20 * Math.log10(v / 32768)).toFixed(1) : "-inf");
      const pct = ((clipped / samples) * 100).toFixed(2);
      return `rms=${db(Math.sqrt(sumSquares / samples))}dBFS peak=${db(peak)}dBFS clipped=${pct}%`;
    },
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
