import process from "node:process";

import { STALE_EXIT_CODE, checkXcodeprojFreshness } from "./lib/xcodegen/fresh.ts";

function main(): void {
  const projectDir = process.argv[2];
  if (process.argv.length !== 3 || projectDir === undefined || projectDir === "") {
    process.stderr.write("usage: node scripts/xcodegen-fresh.ts <macos-project-dir>\n");
    process.exit(2);
  }
  try {
    const state = checkXcodeprojFreshness(projectDir);
    process.exit(state === "fresh" ? 0 : STALE_EXIT_CODE);
  } catch (error: unknown) {
    const message = error instanceof Error ? error.message : String(error);
    process.stderr.write(`xcodegen-fresh: ${message}\n`);
    process.exit(2);
  }
}

main();
