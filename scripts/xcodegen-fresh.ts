import process from "node:process";

import { isXcodeprojFresh } from "./lib/xcodegen-fresh.ts";

const projectDir = process.argv[2];
if (projectDir === undefined || projectDir === "" || !isXcodeprojFresh(projectDir)) {
  process.exit(1);
}
