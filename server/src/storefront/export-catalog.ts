// Writes the client copy of the storefront catalogue (used offline and checked by tests).
// Run from server/: npx tsx src/storefront/export-catalog.ts
import { writeFileSync } from "node:fs";
import { storeCatalogJson } from "./catalog-json.js";
writeFileSync(new URL("../../../client-godot/data/store_catalog.json", import.meta.url), storeCatalogJson());
