import type { Env } from "./env";
import { json, notFound, tooManyRequests, unauthorized } from "./http";
import { withinRateLimit } from "./limits";
import { handleSimplify } from "./simplify/handler";
import { handleStt } from "./stt/proxy";

export { DailyCounter } from "./limits";

// Routing, auth and rate limiting only. Each feature lives in its own folder.
export default {
  async fetch(request: Request, env: Env): Promise<Response> {
    const { pathname } = new URL(request.url);

    if (pathname === "/health") return json({ status: "ok" });
    if (request.headers.get("X-App-Token") !== env.APP_TOKEN) return unauthorized();
    if (!(await withinRateLimit(request, env))) return tooManyRequests("rate limited");

    if (pathname === "/simplify" && request.method === "POST") return handleSimplify(request, env);
    if (pathname === "/stt") return handleStt(request, env);

    return notFound();
  },
} satisfies ExportedHandler<Env>;
