import { afterEach, describe, expect, it, vi } from "vitest";
import type { Env } from "../src/env";
import worker from "../src/index";
import { sparkCostUsd, type SparkUsage } from "../src/simplify/spark";
import { sttCostUsd } from "../src/stt/protocol";
import { fakeCtx, fakeEnv } from "./fakes";

const transcript = "Your appointment with Dr. Santos is on Tuesday at 3:30.";
const validOutput = JSON.stringify({
  simplified: "You see Dr. Santos on Tuesday at 3:30.",
  keyPoints: ["Tuesday 3:30"],
  preservedTerms: ["Dr. Santos", "Tuesday", "3:30"],
});
// 1000 in + 1000 out = $0.00125 + $0.00425 = $0.0055 per call.
const usage: SparkUsage = { prompt_tokens: 1000, completion_tokens: 1000 };

function mockModel(opts: { usage?: SparkUsage; status?: number } = { usage }) {
  const fetchMock = vi.fn(
    async () =>
      new Response(JSON.stringify({ choices: [{ message: { content: validOutput } }], usage: opts.usage }), {
        status: opts.status ?? 200,
      }),
  );
  vi.stubGlobal("fetch", fetchMock);
  return fetchMock;
}

function call(env: Env, path: string, init: RequestInit = {}, token = env.APP_TOKEN) {
  return worker.fetch(
    new Request(`https://worker.test${path}`, {
      ...init,
      headers: { "X-App-Token": token, "Content-Type": "application/json", "CF-Connecting-IP": "203.0.113.7", ...init.headers },
    }),
    env,
    fakeCtx,
  );
}

const post = (env: Env, body: unknown = { transcript }, token?: string) =>
  call(env, "/simplify", { method: "POST", body: JSON.stringify(body) }, token);

afterEach(() => {
  vi.unstubAllGlobals();
  vi.useRealTimers();
});

describe("rate limit", () => {
  it("returns 429 without calling the model when the client is over the limit", async () => {
    const fetchMock = mockModel();
    const env = fakeEnv({ RATE_LIMITER: { limit: vi.fn(async () => ({ success: false })) } });
    const res = await post(env);
    expect(res.status).toBe(429);
    expect(await res.json()).toEqual({ error: "rate limited" });
    expect(fetchMock).not.toHaveBeenCalled();
  });

  it("keys the limit on the client IP", async () => {
    mockModel();
    const env = fakeEnv();
    await post(env);
    expect(env.RATE_LIMITER.limit).toHaveBeenCalledWith({ key: "203.0.113.7" });
  });

  it("checks the app token first, so bad tokens don't use up a client's limit", async () => {
    const env = fakeEnv();
    const res = await post(env, { transcript }, "wrong");
    expect(res.status).toBe(401);
    expect(env.RATE_LIMITER.limit).not.toHaveBeenCalled();
  });

  it("also applies to /stt", async () => {
    const env = fakeEnv({ RATE_LIMITER: { limit: vi.fn(async () => ({ success: false })) } });
    const res = await call(env, "/stt", { headers: { Upgrade: "websocket" } });
    expect(res.status).toBe(429);
  });
});

describe("daily budget", () => {
  it("charges each call's real cost and stops once the budget is spent", async () => {
    const fetchMock = mockModel();
    const env = fakeEnv({ DAILY_BUDGET_USD: "0.01" });
    expect((await post(env)).status).toBe(200); // spent $0.0055
    expect((await post(env)).status).toBe(200); // spent $0.011, now over
    const res = await post(env);
    expect(res.status).toBe(429);
    expect(await res.json()).toEqual({ error: "daily budget reached" });
    expect(fetchMock).toHaveBeenCalledTimes(2);
  });

  it("charges the worst case when the response has no usage", async () => {
    mockModel({ usage: undefined });
    const env = fakeEnv({ DAILY_BUDGET_USD: "0.01" });
    expect((await post(env)).status).toBe(200);
    expect((await post(env)).status).toBe(429);
  });

  it("charges answers that fail the meaning checks too", async () => {
    vi.stubGlobal("fetch", vi.fn(async () => new Response(JSON.stringify({ choices: [{ message: { content: "nope" } }], usage }))));
    const env = fakeEnv({ DAILY_BUDGET_USD: "0.005" });
    expect(await (await post(env)).json()).toMatchObject({ status: "unsafe" });
    expect((await post(env)).status).toBe(429);
  });

  it("doesn't charge failed model calls", async () => {
    mockModel({ status: 500 });
    const env = fakeEnv({ DAILY_BUDGET_USD: "0.001" });
    expect((await post(env)).status).toBe(502);
    expect((await post(env)).status).toBe(502); // still under budget, so the model was called again
  });

  it("resets on the next UTC day", async () => {
    mockModel();
    vi.useFakeTimers({ toFake: ["Date"] });
    const env = fakeEnv({ DAILY_BUDGET_USD: "0.005" });
    vi.setSystemTime(new Date("2026-10-27T23:59:00Z"));
    expect((await post(env)).status).toBe(200);
    expect((await post(env)).status).toBe(429);
    vi.setSystemTime(new Date("2026-10-28T00:01:00Z"));
    expect((await post(env)).status).toBe(200);
  });

  it("doesn't check or charge invalid input, which never reaches the model", async () => {
    const fetchMock = mockModel();
    const env = fakeEnv({ DAILY_BUDGET_USD: "0" });
    expect((await post(env, { transcript: " " })).status).toBe(400);
    expect(fetchMock).not.toHaveBeenCalled();
  });

  it("blocks everything when the budget is missing or not a number", async () => {
    const fetchMock = mockModel();
    const res = await post(fakeEnv({ DAILY_BUDGET_USD: "lots" }));
    expect(res.status).toBe(429);
    expect(fetchMock).not.toHaveBeenCalled();
  });

  it("blocks /stt before opening an upstream session once the budget is spent", async () => {
    const fetchMock = mockModel();
    const res = await call(fakeEnv({ DAILY_BUDGET_USD: "0" }), "/stt", { headers: { Upgrade: "websocket" } });
    expect(res.status).toBe(429);
    expect(fetchMock).not.toHaveBeenCalled();
  });

  it("reports today's spend on GET /budget", async () => {
    mockModel();
    const env = fakeEnv({ DAILY_BUDGET_USD: "10" });
    await post(env);
    const res = await call(env, "/budget");
    expect(await res.json()).toEqual({ day: expect.any(String), spentUsd: 0.0055, budgetUsd: 10 });
  });
});

describe("cost", () => {
  it("prices Muse Spark tokens, with cached input at the cached rate", () => {
    expect(sparkCostUsd({ prompt_tokens: 1_000_000, completion_tokens: 0 })).toBeCloseTo(1.25);
    expect(sparkCostUsd({ prompt_tokens: 0, completion_tokens: 1_000_000 })).toBeCloseTo(4.25);
    expect(sparkCostUsd({ prompt_tokens: 1_000_000, completion_tokens: 0, prompt_tokens_details: { cached_tokens: 1_000_000 } })).toBeCloseTo(0.15);
  });

  it("prices Voice Transcribe at $0.18 per hour of audio", () => {
    expect(sttCostUsd(3_600_000)).toBeCloseTo(0.18);
    expect(sttCostUsd(-5)).toBe(0);
  });
});
