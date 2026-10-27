import type { Env } from "./env";

// Spend protection for the Meta credits. Two layers:
// - a per-client-IP rate limit (Cloudflare Rate Limiting binding, configured in wrangler.jsonc)
// - a global daily cap on /simplify calls, counted in one Durable Object
// TODO(verify): Rate Limiting binding config shape and free-plan availability against Cloudflare docs.

/** True if this client may make another request this minute. Keyed by client IP, never logged. */
export async function withinRateLimit(request: Request, env: Env): Promise<boolean> {
  const key = request.headers.get("CF-Connecting-IP") ?? "unknown";
  const { success } = await env.RATE_LIMITER.limit({ key });
  return success;
}

/** Takes one slot from today's /simplify budget. False once DAILY_SIMPLIFY_CAP is used up (UTC day). */
export async function takeDailySlot(env: Env): Promise<boolean> {
  const counter = env.DAILY_COUNTER.get(env.DAILY_COUNTER.idFromName("simplify"));
  const res = await counter.fetch(`https://daily-counter/take?cap=${encodeURIComponent(env.DAILY_SIMPLIFY_CAP)}`);
  const { allowed } = (await res.json()) as { allowed: boolean };
  return allowed;
}

type CountState = { day: string; count: number };

/**
 * One instance counts calls for the current UTC day. It stores a single {day, count} entry and resets
 * it when the day changes. Requests to one instance run one at a time, so get-then-put can't double count.
 */
export class DailyCounter {
  constructor(private readonly state: DurableObjectState) {}

  async fetch(request: Request): Promise<Response> {
    const cap = Number(new URL(request.url).searchParams.get("cap"));
    const day = new Date().toISOString().slice(0, 10);
    const stored = await this.state.storage.get<CountState>("today");
    const count = stored?.day === day ? stored.count : 0;

    // A missing or invalid cap fails closed: better to block than to overspend.
    const allowed = Number.isFinite(cap) && count < cap;
    if (allowed) await this.state.storage.put<CountState>("today", { day, count: count + 1 });
    return Response.json({ allowed });
  }
}
