// WebSocket proxy to Muse Voice Transcribe so the API key never reaches the app.
// The realtime endpoint authenticates in the first JSON frame (handshake), not an HTTP header.
// TODO(verify): handshake field names and audio config against dev.meta.ai ASR docs (unreachable on the work network).

export interface SttEnv {
  META_API_KEY: string;
  META_STT_URL: string;
}

export async function proxyStt(request: Request, env: SttEnv): Promise<Response> {
  if (request.headers.get("Upgrade")?.toLowerCase() !== "websocket") {
    return new Response("Expected WebSocket upgrade", { status: 426 });
  }

  // Workers open outbound WebSockets via fetch with an https:// URL and an Upgrade header.
  const upstreamRes = await fetch(env.META_STT_URL.replace(/^wss:/, "https:"), {
    headers: { Upgrade: "websocket" },
  });
  const upstream = upstreamRes.webSocket;
  if (!upstream) return new Response("Upstream STT unavailable", { status: 502 });
  upstream.accept();
  upstream.send(JSON.stringify({ type: "handshake", authorization: `Bearer ${env.META_API_KEY}` }));

  const [client, server] = Object.values(new WebSocketPair());
  server.accept();

  server.addEventListener("message", (e) => upstream.send(e.data));
  upstream.addEventListener("message", (e) => server.send(e.data));
  server.addEventListener("close", (e) => upstream.close(e.code, e.reason));
  upstream.addEventListener("close", (e) => server.close(e.code, e.reason));
  server.addEventListener("error", () => upstream.close(1011, "client error"));
  upstream.addEventListener("error", () => server.close(1011, "upstream error"));

  return new Response(null, { status: 101, webSocket: client });
}
