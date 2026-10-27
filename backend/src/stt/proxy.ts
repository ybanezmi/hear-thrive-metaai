import type { Env } from "../env";
import { json } from "../http";
import { buildHandshake, parseClientControl, toClientEvents } from "./protocol";

/** GET /stt (WebSocket): relays app audio to Muse Voice Transcribe and maps results to our client contract. */
export async function handleStt(request: Request, env: Env): Promise<Response> {
  if (request.headers.get("Upgrade")?.toLowerCase() !== "websocket") {
    return json({ error: "expected WebSocket upgrade" }, 426);
  }

  // Workers open outbound WebSockets via fetch with an https:// URL and an Upgrade header.
  const upstreamRes = await fetch(env.META_STT_URL.replace(/^wss:/, "https:"), {
    headers: { Upgrade: "websocket" },
  }).catch(() => null);
  const upstream = upstreamRes?.webSocket;
  if (!upstream) return json({ error: "upstream", status: upstreamRes?.status ?? 504 }, 502);
  upstream.accept();
  upstream.send(buildHandshake({ apiKey: env.META_API_KEY, model: env.MUSE_TRANSCRIBE_MODEL }));

  const [client, server] = Object.values(new WebSocketPair());
  server.accept();

  server.addEventListener("message", (e) => {
    if (typeof e.data === "string") {
      if (parseClientControl(e.data) === "end") upstream.close(1000, "client finished");
      return;
    }
    upstream.send(e.data);
  });
  upstream.addEventListener("message", (e) => {
    for (const event of toClientEvents(e.data)) server.send(JSON.stringify(event));
  });
  server.addEventListener("close", () => upstream.close(1000, "client closed"));
  upstream.addEventListener("close", () => server.close(1000, "upstream closed"));
  server.addEventListener("error", () => upstream.close(1011, "client error"));
  upstream.addEventListener("error", () => {
    server.send(JSON.stringify({ type: "error", code: "upstream" }));
    server.close(1011, "upstream error");
  });

  return new Response(null, { status: 101, webSocket: client });
}
