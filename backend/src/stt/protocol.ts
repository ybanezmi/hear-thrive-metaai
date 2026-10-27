// Two protocols meet here:
//  1. Our client contract (stable; the iOS app builds against it):
//     - app → Worker: binary frames of raw PCM, 16-bit little-endian, mono, 16 kHz, sent in real time;
//       then the text frame {"type":"end"} when the speaker finishes.
//     - Worker → app: {"type":"transcript","turn":string,"text":string,"final":boolean}
//                     {"type":"error","code":"upstream"}
//  2. Meta's realtime ASR protocol (wss://api.meta.ai/v1/asr/realtime). Known from public notes: auth goes in
//     the first JSON text frame within 10 s; audio is PCM s16le mono at 24 or 16 kHz; endpointing events are
//     speechStart, transcript, speechEnd, speechComplete; turns carry an id.
// TODO(verify): every Meta field name below (handshake keys, turn_id, text, error) against dev.meta.ai/docs/speech-to-text.

export const CLIENT_SAMPLE_RATE = 16000;

export type ClientEvent =
  | { type: "transcript"; turn: string; text: string; final: boolean }
  | { type: "error"; code: "upstream" };

export function buildHandshake(opts: { apiKey: string; model: string }): string {
  return JSON.stringify({
    authorization: `Bearer ${opts.apiKey}`,
    model: opts.model,
    mode: "ENDPOINTING",
    audio: { encoding: "pcm_s16le", sample_rate: CLIENT_SAMPLE_RATE, channels: 1 },
  });
}

/** Maps one upstream message to zero or more client events. Unknown or malformed messages are dropped. */
export function toClientEvents(raw: string | ArrayBuffer): ClientEvent[] {
  if (typeof raw !== "string") return [];
  let msg: { type?: unknown; turn_id?: unknown; text?: unknown };
  try {
    msg = JSON.parse(raw);
  } catch {
    return [];
  }
  const turn = String(msg.turn_id ?? "");
  const text = typeof msg.text === "string" ? msg.text : "";

  switch (msg.type) {
    case "transcript":
      return [{ type: "transcript", turn, text, final: false }];
    case "speechComplete":
      return [{ type: "transcript", turn, text, final: true }];
    case "error":
      return [{ type: "error", code: "upstream" }];
    default:
      return [];
  }
}

/** Text frames from the app are control messages; only "end" exists. */
export function parseClientControl(raw: string): "end" | null {
  try {
    return (JSON.parse(raw) as { type?: unknown }).type === "end" ? "end" : null;
  } catch {
    return null;
  }
}
