import { simplify, UpstreamError, type SimplifyEnv } from "./simplify";
import { proxyStt, type SttEnv } from "./stt";

export interface Env extends SimplifyEnv, SttEnv {
  // Shared token so random callers can't spend our credits. It ships in the app, so it only deters casual abuse.
  APP_TOKEN: string;
}

const MAX_TRANSCRIPT_CHARS = 4000;

const json = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), { status, headers: { "Content-Type": "application/json" } });

export default {
  async fetch(request: Request, env: Env): Promise<Response> {
    const { pathname } = new URL(request.url);

    if (pathname === "/health") return json({ status: "ok" });

    if (request.headers.get("X-App-Token") !== env.APP_TOKEN) return json({ error: "unauthorized" }, 401);

    if (pathname === "/stt") return proxyStt(request, env);

    if (pathname === "/simplify" && request.method === "POST") {
      const body = (await request.json().catch(() => null)) as { transcript?: unknown } | null;
      const transcript = body?.transcript;
      if (typeof transcript !== "string" || transcript.trim() === "" || transcript.length > MAX_TRANSCRIPT_CHARS) {
        return json({ error: "transcript must be a non-empty string up to 4000 chars" }, 400);
      }
      try {
        return json(await simplify(transcript, env));
      } catch (e) {
        if (e instanceof UpstreamError) return json({ error: "upstream", status: e.status }, 502);
        throw e;
      }
    }

    return json({ error: "not found" }, 404);
  },
} satisfies ExportedHandler<Env>;
