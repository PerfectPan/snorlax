import { knip } from '@perfectpan/lint-config/knip';
import type { KnipConfig } from 'knip';

// Package entry points resolve from package.json bin/exports; the inline *.test.ts
// files are discovered by vitest. apps/macos is the Swift host and has no
// JavaScript for Knip to analyze. Both `knip` and `knip --production` run in `pnpm run check`.
const config: KnipConfig = {
  ...knip,
  // `scripts` is repo-only automation (not shipped), so exclude it in `--production` runs.
  ignoreWorkspaces: ['scripts!'],
  workspaces: {
    '.': {},
    'packages/collector': {
      project: ['**/*.{ts,mts,cts,js,mjs,cjs}!', '!test/**!']
    },
    'packages/protocol': {
      project: ['**/*.{ts,mts,cts,js,mjs,cjs}!', '!scripts/**!'],
      // quicktype is a CLI spawned by scripts/generate-swift.ts for Swift codegen.
      ignoreDependencies: ['quicktype']
    },
    'packages/worker': {
      project: ['**/*.{ts,mts,cts,js,mjs,cjs}!', '!test/**!'],
      // src/index.ts is the Worker entry built by `cf`; cloudflare.config.ts is read by the `cf` CLI.
      entry: ['src/index.ts!', 'cloudflare.config.ts'],
      // wrangler is the bundling engine behind `cf` (see pnpm-workspace.yaml).
      ignoreDependencies: ['wrangler']
    },
    scripts: {
      // Ad-hoc measurement entry point, run directly with Node.
      entry: ['measure-scan.ts'],
      // xcodegen is a Homebrew CLI invoked optionally in macOS integration tests.
      ignoreBinaries: ['xcodegen']
    }
  }
};

export default config;
