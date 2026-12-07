import { readFileSync } from "node:fs";
import { describe, expect, it } from "vitest";
import { storeCatalogJson } from "./catalog-json.js";

describe("client store catalogue", () => {
  it("matches the server catalogue (re-run: npx tsx src/storefront/export-catalog.ts)", () => {
    const client = readFileSync(new URL("../../../client-godot/data/store_catalog.json", import.meta.url), "utf8");
    expect(client).toBe(storeCatalogJson());
  });
});
