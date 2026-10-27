import { afterEach, describe, expect, it, vi } from "vitest";
import type { Env } from "../src/env";
import worker from "../src/index";
import { fakeEnv } from "./fakes";

const transcript = "Your appointment with Dr. Santos is on Tuesday at 3:30.";
const validOutput = JSON.stringify({
  simplified: "You see Dr. Santos on Tuesday at 3:30.",
  keyPoints: ["Tuesday 3:30"],
  preservedTerms: ["Dr. Santos", "Tuesday", "3:30"],
});

function mockModel() {
  const fetchMock = vi.fn(async () => new Response(JSON.stringify({ choices: [{ message: { content: validOutput } }] })));
  vi.stubGlobal("fetch", fetchMock);
  return fetchMock;
}

function post(env: Env, body: unknown = { transcript }, token = env.APP_TOKEN) {
  return worker.fetch(
    new Request("https://worker.test/simplify", {
      method: "POST",
      headers: { "X-App-Token": token, "Content-Type": "application/json", "CF-Connecting-IP": "203.0.113.7" },
      body: JSON.stringify(body),
    }),
    env,
  );
}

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
    const res = await worker.fetch(
      new Request("https://worker.test/stt", { headers: { "X-App-Token": env.APP_TOKEN, Upgrade: "websocket" } }),
      env,
    );
    expect(res.status).toBe(429);
  });
});

describe("daily /simplify cap", () => {
  it("allows calls up to the cap, then returns 429 without calling the model", async () => {
    const fetchMock = mockModel();
    const env = fakeEnv({ DAILY_SIMPLIFY_CAP: "2" });
    expect((await post(env)).status).toBe(200);
    expect((await post(env)).status).toBe(200);
    const res = await post(env);
    expect(res.status).toBe(429);
    expect(await res.json()).toEqual({ error: "daily cap reached" });
    expect(fetchMock).toHaveBeenCalledTimes(2);
  });

  it("resets on the next UTC day", async () => {
    mockModel();
    vi.useFakeTimers({ toFake: ["Date"] });
    const env = fakeEnv({ DAILY_SIMPLIFY_CAP: "1" });
    vi.setSystemTime(new Date("2026-10-27T23:59:00Z"));
    expect((await post(env)).status).toBe(200);
    expect((await post(env)).status).toBe(429);
    vi.setSystemTime(new Date("2026-10-28T00:01:00Z"));
    expect((await post(env)).status).toBe(200);
  });

  it("doesn't count invalid input, which never reaches the model", async () => {
    mockModel();
    const env = fakeEnv({ DAILY_SIMPLIFY_CAP: "1" });
    expect((await post(env, { transcript: " " })).status).toBe(400);
    expect((await post(env)).status).toBe(200);
  });

  it("blocks everything when the cap is missing or not a number", async () => {
    const fetchMock = mockModel();
    const res = await post(fakeEnv({ DAILY_SIMPLIFY_CAP: "lots" }));
    expect(res.status).toBe(429);
    expect(fetchMock).not.toHaveBeenCalled();
  });
});
