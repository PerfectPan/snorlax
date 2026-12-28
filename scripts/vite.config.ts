import { defineLint, fmt } from "@perfectpan/lint-config/vite-plus";
import { defineConfig } from "vite-plus";

export default defineConfig({ fmt, lint: defineLint({ ignorePatterns: ["node_modules/**"] }) });
