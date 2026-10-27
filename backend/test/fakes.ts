import { vi } from "vitest";
import type { Env } from "../src/env";
import { DailyCounter } from "../src/limits";

/** In-memory stand-in for a Durable Object namespace holding one real DailyCounter. */
export function fakeCounterNamespace() {
  const data = new Map<string, unknown>();
  const storage = {
    get: async (key: string) => data.get(key),
    put: async (key: string, value: unknown) => void data.set(key, value),
  };
  const counter = new DailyCounter({ storage } as unknown as DurableObjectState);
  const stub = { fetch: (url: string) => counter.fetch(new Request(url)) };
  return { idFromName: () => ({}), get: () => stub } as unknown as DurableObjectNamespace;
}

export function fakeEnv(overrides: Partial<Env> = {}): Env {
  return {
    APP_TOKEN: "test-token",
    META_API_KEY: "test-key",
    META_API_BASE: "https://api.example.test/v1",
    MUSE_SPARK_MODEL: "test-model",
    META_STT_URL: "wss://api.example.test/v1/asr/realtime",
    MUSE_TRANSCRIBE_MODEL: "test-transcribe",
    DAILY_SIMPLIFY_CAP: "100",
    RATE_LIMITER: { limit: vi.fn(async () => ({ success: true })) },
    DAILY_COUNTER: fakeCounterNamespace(),
    ...overrides,
  };
}
