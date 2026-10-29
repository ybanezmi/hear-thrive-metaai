import type { Env } from "../env";
import { json, tooManyRequests } from "../http";
import { budgetLeft, chargeBudget } from "../limits";
import {
  buildHandshake,
  CLIENT_BYTES_PER_MS,
  type ClientEvent,
  createAudioMeter,
  createUpstreamMapper,
  describeUpstream,
  END_STREAM_FRAME,
  parseClientControl,
  sttCostUsd,
} from "./protocol";

// Audio buffered while Meta acknowledges the handshake. More than this means upstream is stuck.
const MAX_PENDING_MS = 10_000;
// After the app's "end" we send Meta endStream and wait for Meta to close the socket. This is the most we wait.
const END_TIMEOUT_MS = 5_000;
// Audio is charged to the daily budget in chunks this long, plus the remainder when the session ends.
const CHARGE_EVERY_MS = 10_000;

/** GET /stt (WebSocket): relays app audio to Muse Voice Transcribe and maps results to our client contract. */
export async function handleStt(request: Request, env: Env, ctx: ExecutionContext): Promise<Response> {
  if (request.headers.get("Upgrade")?.toLowerCase() !== "websocket") {
    return json({ error: "expected WebSocket upgrade" }, 426);
  }
  if (!(await budgetLeft(env))) return tooManyRequests("daily budget reached");

  // Workers open outbound WebSockets via fetch with an https:// URL and an Upgrade header.
  const upstreamRes = await fetch(env.META_STT_URL.replace(/^wss:/, "https:"), {
    headers: { Upgrade: "websocket" },
  }).catch(() => null);
  const upstream = upstreamRes?.webSocket;
  if (!upstream) return json({ error: "upstream", status: upstreamRes?.status ?? 504 }, 502);
  upstream.accept();
  // Since compatibility date 2026-03-17 binary messages default to Blob, and send(Blob) would forward the text
  // "[object Blob]" instead of audio. Ask for ArrayBuffers on both sockets.
  upstream.binaryType = "arraybuffer";
  upstream.send(buildHandshake({ apiKey: env.META_API_KEY, model: env.MUSE_TRANSCRIBE_MODEL }));

  const [client, server] = Object.values(new WebSocketPair());
  server.accept();
  server.binaryType = "arraybuffer";

  const mapUpstream = createUpstreamMapper();
  const startedAt = Date.now();
  // Debug log of event types and timing only (see describeUpstream). Never transcripts or audio.
  const logging = env.LOG_STT_EVENTS === "true";
  const log = logging ? (line: string) => console.log(`stt +${Date.now() - startedAt}ms ${line}`) : () => {};
  const meter = logging ? createAudioMeter() : null;
  let firstAudioAt = 0;
  let ready = false;
  let pending: ArrayBuffer[] = [];
  let pendingBytes = 0;
  let ending = false;
  let closed = false;
  let sentMs = 0;
  let chargedMs = 0;

  const toClient = (event: ClientEvent) => {
    try {
      server.send(JSON.stringify(event));
    } catch {
      // Client already gone.
    }
  };

  // Charges audio sent so far: whole chunks while streaming, everything when the session ends.
  // Once the budget is used up, the session ends with a "budget" error.
  const charge = (final: boolean) => {
    const due = final ? sentMs - chargedMs : Math.floor((sentMs - chargedMs) / CHARGE_EVERY_MS) * CHARGE_EVERY_MS;
    if (due <= 0) return;
    chargedMs += due;
    const work = chargeBudget(env, sttCostUsd(due)).then(async () => {
      if (!final && !(await budgetLeft(env))) {
        toClient({ type: "error", code: "budget" });
        close(1000, "daily budget reached");
      }
    });
    ctx.waitUntil(work.catch(() => {}));
  };

  const close = (code: number, reason: string) => {
    if (closed) return;
    closed = true;
    for (const socket of [upstream, server]) {
      try {
        socket.close(code, reason);
      } catch {
        // Already closed.
      }
    }
    charge(true);
  };

  const sendUpstream = (audio: ArrayBuffer) => {
    upstream.send(audio);
    sentMs += audio.byteLength / CLIENT_BYTES_PER_MS;
    charge(false);
  };

  server.addEventListener("message", (e) => {
    if (typeof e.data === "string") {
      if (parseClientControl(e.data) === "end" && !ending) {
        ending = true;
        // Audio should arrive in real time: sentMs close to the wall-clock time since the first chunk.
        const wallMs = firstAudioAt ? Date.now() - firstAudioAt : 0;
        log(`app end, sentMs=${Math.round(sentMs)} wallMs=${wallMs} ${meter?.describe() ?? ""}`);
        if (!ready) return close(1000, "client finished");
        // Meta finishes the last turn, sends it, then closes; its close closes the app's socket too.
        try {
          upstream.send(END_STREAM_FRAME);
        } catch {
          return close(1000, "client finished");
        }
        setTimeout(() => {
          if (!closed) log("end timeout: Meta didn't close in time");
          close(1000, "client finished");
        }, END_TIMEOUT_MS);
      }
      return;
    }
    if (ending || closed) return;
    if (!firstAudioAt) firstAudioAt = Date.now();
    meter?.add(e.data);
    if (ready) return sendUpstream(e.data);
    pendingBytes += e.data.byteLength;
    if (pendingBytes > MAX_PENDING_MS * CLIENT_BYTES_PER_MS) {
      toClient({ type: "error", code: "upstream" });
      return close(1011, "upstream not ready");
    }
    pending.push(e.data);
  });

  upstream.addEventListener("message", (e) => {
    log(describeUpstream(e.data));
    const update = mapUpstream(e.data);
    if (update.ready && !ready) {
      ready = true;
      toClient({ type: "ready" });
      for (const audio of pending) sendUpstream(audio);
      pending = [];
    }
    for (const event of update.events) toClient(event);
  });

  server.addEventListener("close", () => {
    log("app closed");
    close(1000, "client closed");
  });
  upstream.addEventListener("close", (e) => {
    log(`Meta closed, code=${e.code}`);
    close(1000, "upstream closed");
  });
  server.addEventListener("error", () => close(1011, "client error"));
  upstream.addEventListener("error", () => {
    toClient({ type: "error", code: "upstream" });
    close(1011, "upstream error");
  });

  return new Response(null, { status: 101, webSocket: client });
}
