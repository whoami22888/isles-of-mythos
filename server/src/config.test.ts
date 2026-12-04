import { afterEach, describe, expect, it, vi } from "vitest";

const strongSecret = "x".repeat(40);

async function loadConfig(env: Record<string, string | undefined>) {
  vi.resetModules();
  for (const [key, value] of Object.entries(env)) vi.stubEnv(key, value);
  return (await import("./config.js")).config;
}

describe("production configuration fails closed", () => {
  afterEach(() => {
    vi.unstubAllEnvs();
    vi.resetModules();
  });

  it("refuses to start when NODE_ENV=production but ENVIRONMENT is unset", async () => {
    await expect(
      loadConfig({ NODE_ENV: "production", ENVIRONMENT: undefined, JWT_SECRET: undefined, DATABASE_URL: undefined }),
    ).rejects.toThrow("ENVIRONMENT must be set explicitly when NODE_ENV=production");
  });

  it("requires REDIS_URL in production", async () => {
    await expect(
      loadConfig({
        NODE_ENV: "production",
        ENVIRONMENT: "production",
        JWT_SECRET: strongSecret,
        DATABASE_URL: "postgres://u:p@db:5432/isles",
        CORS_ORIGIN: "https://game.example",
        REDIS_URL: "",
      }),
    ).rejects.toThrow("REDIS_URL is required in production");
  });

  it("accepts a complete production configuration", async () => {
    const config = await loadConfig({
      NODE_ENV: "production",
      ENVIRONMENT: "production",
      JWT_SECRET: strongSecret,
      DATABASE_URL: "postgres://u:p@db:5432/isles",
      CORS_ORIGIN: "https://game.example",
      REDIS_URL: "redis://redis:6379",
    });
    expect(config.environment).toBe("production");
    expect(config.redisUrl).toBe("redis://redis:6379");
    expect(config.jwtSecret).toBe(strongSecret);
  });

  it("still defaults to development outside the production image", async () => {
    const config = await loadConfig({ NODE_ENV: "test", ENVIRONMENT: undefined });
    expect(config.environment).toBe("development");
  });
});
