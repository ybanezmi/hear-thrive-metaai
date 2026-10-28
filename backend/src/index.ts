import type { Env } from "./env";
import { json, notFound, tooManyRequests, unauthorized } from "./http";
import { budgetStatus, withinRateLimit } from "./limits";
import { handleRead } from "./read/handler";
import { handleSimplify } from "./simplify/handler";
import { handleStt } from "./stt/proxy";

export { DailyBudget } from "./limits";

// Routing, auth and rate limiting only. Each feature lives in its own folder.
export default {
  async fetch(request: Request, env: Env, ctx: ExecutionContext): Promise<Response> {
    const { pathname } = new URL(request.url);

    if (pathname === "/health") return json({ status: "ok" });
    if (request.headers.get("X-App-Token") !== env.APP_TOKEN) return unauthorized();
    if (!(await withinRateLimit(request, env))) return tooManyRequests("rate limited");

    if (pathname === "/simplify" && request.method === "POST") return handleSimplify(request, env);
    if (pathname === "/read" && request.method === "POST") return handleRead(request, env);
    if (pathname === "/stt") return handleStt(request, env, ctx);
    if (pathname === "/budget" && request.method === "GET") {
      const { day, spentUsd, budgetUsd } = await budgetStatus(env);
      return json({ day, spentUsd, budgetUsd });
    }

    return notFound();
  },
} satisfies ExportedHandler<Env>;
