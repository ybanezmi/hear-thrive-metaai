/** Worker bindings. Secrets: META_API_KEY, APP_TOKEN. Everything else is a var in wrangler.jsonc. */
export interface Env {
  META_API_KEY: string;
  /** Shared token so random callers can't spend our credits. It ships in the app, so it only deters casual abuse. */
  APP_TOKEN: string;
  META_API_BASE: string;
  MUSE_SPARK_MODEL: string;
  META_STT_URL: string;
  MUSE_TRANSCRIBE_MODEL: string;
  /** Max /simplify calls per UTC day across all clients. A var, so it can change without a code change. */
  DAILY_SIMPLIFY_CAP: string;
  RATE_LIMITER: RateLimit;
  DAILY_COUNTER: DurableObjectNamespace;
}
