import type { Env } from "./env";

// Spend protection for the Meta credits. Two layers:
// - a per-client-IP rate limit (Cloudflare Rate Limiting binding, configured in wrangler.jsonc)
// - a daily budget in US dollars, shared by /simplify and /stt, kept in one Durable Object. Calls are charged
//   their cost after the fact (tokens for Muse Spark, audio for Voice Transcribe), so the last call of a day can
//   go over the budget by about one call's cost.
// The Rate Limiting binding and the SQLite Durable Object deploy and run on the Workers free plan (checked 2026-10-29).

/** True if this client may make another request this minute. Keyed by client IP, never logged. */
export async function withinRateLimit(request: Request, env: Env): Promise<boolean> {
  const key = request.headers.get("CF-Connecting-IP") ?? "unknown";
  const { success } = await env.RATE_LIMITER.limit({ key });
  return success;
}

export type BudgetStatus = { day: string; spentUsd: number; budgetUsd: number; allowed: boolean };

const budget = (env: Env) => env.DAILY_BUDGET.get(env.DAILY_BUDGET.idFromName("meta"));

/** Today's spend against DAILY_BUDGET_USD (UTC day). */
export async function budgetStatus(env: Env): Promise<BudgetStatus> {
  const res = await budget(env).fetch(`https://daily-budget/status?limit=${encodeURIComponent(env.DAILY_BUDGET_USD)}`);
  const { day, spentUsd, allowed } = (await res.json()) as Omit<BudgetStatus, "budgetUsd">;
  return { day, spentUsd, budgetUsd: Number(env.DAILY_BUDGET_USD), allowed };
}

/** True while today's spend is under the budget. */
export async function budgetLeft(env: Env): Promise<boolean> {
  return (await budgetStatus(env)).allowed;
}

/** Adds the cost of a Meta call to today's spend. */
export async function chargeBudget(env: Env, usd: number): Promise<void> {
  if (!(usd > 0)) return;
  await budget(env).fetch(`https://daily-budget/charge?usd=${usd}`);
}

type SpendState = { day: string; spentMicroUsd: number };

/**
 * One instance keeps today's spend as a single {day, spentMicroUsd} entry and resets it when the UTC day changes.
 * Requests to one instance run one at a time, so get-then-put can't lose a charge.
 */
export class DailyBudget {
  constructor(private readonly state: DurableObjectState) {}

  async fetch(request: Request): Promise<Response> {
    const url = new URL(request.url);
    const day = new Date().toISOString().slice(0, 10);
    const stored = await this.state.storage.get<SpendState>("today");
    let spent = stored?.day === day ? stored.spentMicroUsd : 0;

    if (url.pathname === "/charge") {
      const usd = Number(url.searchParams.get("usd"));
      if (Number.isFinite(usd) && usd > 0) spent += Math.ceil(usd * 1e6);
      await this.state.storage.put<SpendState>("today", { day, spentMicroUsd: spent });
    }

    // A missing or invalid budget fails closed: better to block than to overspend.
    const limit = Number(url.searchParams.get("limit"));
    const allowed = Number.isFinite(limit) && spent < limit * 1e6;
    return Response.json({ day, spentUsd: spent / 1e6, allowed });
  }
}
