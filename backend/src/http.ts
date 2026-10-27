export const json = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), { status, headers: { "Content-Type": "application/json" } });

export const badRequest = (message: string) => json({ error: message }, 400);
export const unauthorized = () => json({ error: "unauthorized" }, 401);
export const notFound = () => json({ error: "not found" }, 404);
export const tooManyRequests = (message: string) => json({ error: message }, 429);

/** The Meta Model API answered with a non-2xx status. Surfaces as a 502 without upstream details. */
export class UpstreamError extends Error {
  constructor(readonly status: number) {
    super(`Meta Model API returned ${status}`);
  }
}
