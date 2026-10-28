import { afterEach, describe, expect, it, vi } from "vitest";
import worker from "../src/index";
import { fakeCtx, fakeEnv } from "./fakes";

const env = fakeEnv();

const transcript = "Your appointment with Dr. Santos is on Tuesday at 3:30.";

function mockModel(content: string, status = 200) {
  const fetchMock = vi.fn(async () =>
    new Response(JSON.stringify({ choices: [{ message: { content } }] }), { status }),
  );
  vi.stubGlobal("fetch", fetchMock);
  return fetchMock;
}

function post(body: unknown, token = env.APP_TOKEN) {
  return worker.fetch(
    new Request("https://worker.test/simplify", {
      method: "POST",
      headers: { "X-App-Token": token, "Content-Type": "application/json" },
      body: JSON.stringify(body),
    }),
    env,
    fakeCtx,
  );
}

afterEach(() => vi.unstubAllGlobals());

describe("POST /simplify", () => {
  it("returns validated output and sends the key upstream", async () => {
    const fetchMock = mockModel(
      JSON.stringify({
        simplified: "You see Dr. Santos on Tuesday at 3:30.",
        keyPoints: ["Tuesday 3:30"],
        preservedTerms: ["Dr. Santos", "Tuesday", "3:30"],
      }),
    );
    const res = await post({ transcript });
    expect(res.status).toBe(200);
    expect(await res.json()).toMatchObject({ status: "ok", result: { simplified: "You see Dr. Santos on Tuesday at 3:30." } });
    const [url, init] = fetchMock.mock.calls[0] as unknown as [string, RequestInit];
    expect(url).toBe("https://api.example.test/v1/chat/completions");
    expect((init.headers as Record<string, string>).Authorization).toBe("Bearer test-key");
  });

  it("flags output that fails meaning checks as unsafe", async () => {
    mockModel(JSON.stringify({ simplified: "You see a doctor soon.", keyPoints: [], preservedTerms: [] }));
    const res = await post({ transcript });
    expect(await res.json()).toMatchObject({ status: "unsafe" });
  });

  it("flags non-JSON model output as unsafe", async () => {
    mockModel("sorry, I can't");
    const res = await post({ transcript });
    expect(await res.json()).toMatchObject({ status: "unsafe" });
  });

  it("returns 502 when the model API fails", async () => {
    mockModel("", 500);
    const res = await post({ transcript });
    expect(res.status).toBe(502);
  });

  it("returns 502 when the model API is unreachable or times out", async () => {
    vi.stubGlobal("fetch", vi.fn(async () => {
      throw new DOMException("timed out", "TimeoutError");
    }));
    const res = await post({ transcript });
    expect(res.status).toBe(502);
  });

  it("rejects a missing app token", async () => {
    const res = await post({ transcript }, "wrong");
    expect(res.status).toBe(401);
  });

  it("asks for English by default and Bisaya when chosen", async () => {
    const ok = JSON.stringify({ simplified: "Sa Tuesday, alas 3:30, si Dr. Santos.", keyPoints: [], preservedTerms: ["Dr. Santos", "Tuesday", "3:30"] });
    const systemOf = (mock: ReturnType<typeof mockModel>) =>
      JSON.parse((mock.mock.calls[0] as unknown as [string, RequestInit])[1].body as string).messages[0].content as string;

    const english = mockModel(ok);
    await post({ transcript });
    expect(systemOf(english)).toContain("in English.");

    const bisaya = mockModel(ok);
    const res = await post({ transcript, language: "bisaya" });
    expect(systemOf(bisaya)).toContain("Cebuano (Bisaya)");
    expect(await res.json()).toMatchObject({ status: "ok", result: { simplified: "Sa Tuesday, alas 3:30, si Dr. Santos." } });
  });

  it("rejects an unknown language", async () => {
    const res = await post({ transcript, language: "klingon" });
    expect(res.status).toBe(400);
  });

  it("rejects an empty transcript", async () => {
    const res = await post({ transcript: " " });
    expect(res.status).toBe(400);
  });
});
