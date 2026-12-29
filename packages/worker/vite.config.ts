import { defineLint, fmt } from "@perfectpan/lint-config/vite-plus";
import { defineConfig } from "vite-plus";

// The Worker bundle is `cf build`'s job; vite-plus carries only the lint, format and
// test configuration every package has.
export default defineConfig({
  fmt,
  lint: defineLint({ ignorePatterns: ["node_modules/**"] })
});
