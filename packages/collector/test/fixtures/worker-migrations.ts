import { readdirSync, readFileSync } from "node:fs";
import { join } from "node:path";
import type { DatabaseSync } from "node:sqlite";
import { fileURLToPath } from "node:url";

const migrationsDir = fileURLToPath(new URL("../../../worker/migrations", import.meta.url));

/** Applies every committed worker D1 migration in filename order to an in-memory SQLite database. */
export const applyWorkerMigrations = (database: DatabaseSync): void => {
  for (const name of readdirSync(migrationsDir)
    .filter((entry) => entry.endsWith(".sql"))
    .sort()) {
    database.exec(readFileSync(join(migrationsDir, name), "utf8"));
  }
};
