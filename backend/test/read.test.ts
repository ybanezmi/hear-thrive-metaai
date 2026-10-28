import { afterEach, describe, expect, it, vi } from "vitest";
import worker from "../src/index";
import { validateRead } from "../src/read/validate";
import { fakeCtx, fakeEnv } from "./fakes";

const env = fakeEnv();

// Not a real photo: just enough base64 to start like a JPEG. Synthetic test data only.
const image = "/9j/4AAQSkZJRgABAQAAAQABAAD=";
const seenText = "Clinic not open Tuesday. Open Wednesday 9:00.";

function mockModel(content: string, status = 200) {
  const fetchMock = vi.fn(async () =>
    new Response(JSON.stringify({ choices: [{ message: { content } }] }), { status }),
  );
  vi.stubGlobal("fetch", fetchMock);
  return fetchMock;
}

function post(body: unknown, token = env.APP_TOKEN) {
  return worker.fetch(
    new Request("https://worker.test/read", {
      method: "POST",
      headers: { "X-App-Token": token, "Content-Type": "application/json" },
      body: JSON.stringify(body),
    }),
    env,
    fakeCtx,
  );
}

const good = {
  seenText,
  simplified: "The clinic is not open on Tuesday. It opens Wednesday at 9:00.",
  keyPoints: ["Not open Tuesday"],
  preservedTerms: ["Tuesday", "Wednesday", "9:00"],
};

afterEach(() => vi.unstubAllGlobals());

describe("POST /read", () => {
  it("returns the copied text and validated simpler words, sending the photo as an image_url", async () => {
    const fetchMock = mockModel(JSON.stringify(good));
    const res = await post({ image });
    expect(res.status).toBe(200);
    expect(await res.json()).toEqual({ status: "ok", result: good });

    const [, init] = fetchMock.mock.calls[0] as unknown as [string, RequestInit];
    const sent = JSON.parse(init.body as string);
    expect(sent.messages[1].content[1]).toEqual({ type: "image_url", image_url: { url: `data:image/jpeg;base64,${image}` } });
    expect(sent.response_format.json_schema.name).toBe("read");
    expect(sent.messages[0].content).toContain("in English.");
  });

  it("asks for Bisaya when chosen", async () => {
    const fetchMock = mockModel(JSON.stringify(good));
    await post({ image, language: "bisaya" });
    const sent = JSON.parse((fetchMock.mock.calls[0] as unknown as [string, RequestInit])[1].body as string);
    expect(sent.messages[0].content).toContain("exactly as it appears in seenText");
  });

  it("says no_text when the photo has no readable text", async () => {
    mockModel(JSON.stringify({ seenText: " ", simplified: "", keyPoints: [], preservedTerms: [] }));
    expect(await (await post({ image })).json()).toEqual({ status: "no_text" });
  });

  it("flags simpler words that drop a negation as unsafe, keeping the copied text", async () => {
    mockModel(JSON.stringify({ ...good, simplified: "The clinic is open Tuesday and Wednesday at 9:00." }));
    expect(await (await post({ image })).json()).toMatchObject({ status: "unsafe", seenText });
  });

  it("flags non-JSON model output as unsafe", async () => {
    mockModel("sorry");
    expect(await (await post({ image })).json()).toMatchObject({ status: "unsafe" });
  });

  it("returns 502 when the model API fails", async () => {
    mockModel("", 500);
    expect((await post({ image })).status).toBe(502);
  });

  it("rejects input that is not a base64 JPEG, or too big", async () => {
    expect((await post({ image: "iVBORw0KGgo=" })).status).toBe(400);
    expect((await post({ image: "/9j/<script>" })).status).toBe(400);
    expect((await post({ image: "/9j/" + "A".repeat(2_000_000) })).status).toBe(400);
    expect((await post({ image, language: "klingon" })).status).toBe(400);
  });

  it("rejects a missing app token", async () => {
    expect((await post({ image }, "wrong")).status).toBe(401);
  });

  it("blocks reads once the daily budget is spent", async () => {
    const fetchMock = mockModel(JSON.stringify(good));
    const res = await worker.fetch(
      new Request("https://worker.test/read", {
        method: "POST",
        headers: { "X-App-Token": env.APP_TOKEN },
        body: JSON.stringify({ image }),
      }),
      fakeEnv({ DAILY_BUDGET_USD: "0" }),
      fakeCtx,
    );
    expect(res.status).toBe(429);
    expect(fetchMock).not.toHaveBeenCalled();
  });
});

describe("validateRead", () => {
  it("rejects a missing seenText", () => {
    expect(validateRead({ simplified: "x", keyPoints: [], preservedTerms: [] })).toMatchObject({ status: "unsafe" });
  });

  it("rejects preserved terms that are not in the copied text", () => {
    const out = validateRead({ ...good, preservedTerms: ["Friday"] });
    expect(out).toMatchObject({ status: "unsafe", seenText });
  });
});
