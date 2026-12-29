# Agent Guidelines

This repository is intended to become a maintainable, publishable project. Treat every change as if it may be reviewed, packaged, indexed, and installed by users.

## Working Rules

- Keep changes scoped to the user request and nearby code.
- Prefer existing project patterns over new abstractions.
- Do not commit local config, credentials, generated logs, temporary workspaces, build artifacts, or machine-specific paths.
- Do not add private tokens, internal hostnames, private repository names, or personal filesystem paths.
- Use `rg` for searches when available.
- Update tests and documentation when behavior changes.

## Project Rules

snorlax reads coding-agent logs, so these rules apply to every change and to every agent working on it:

- Tests use repository fixtures and logs generated under a temporary `HOME`.
- Parse unknown data (agent records, files, HTTP bodies, CLI output) with `zod/mini` schemas at the boundary. Do
  not write shape guards by hand: no `asRecord`/`isRecord`-style helpers and no inline
  `typeof value === "object" && value !== null` checks on unknown values.
- Tests advance time through an injected clock (the agent-kit `Platform` clock, or fake timers when the code uses
  global timers). Never assert on real elapsed time.
- A test or command that sets a temporary `HOME` removes it afterwards:
  `H=$(mktemp -d); HOME=$H <command>; s=$?; rm -rf "$H"; exit $s`.
- Uploads carry only the bucket fields defined in `docs/architecture/overview.md` and `packages/protocol/src/bucket.ts` (numbers, device id, UTC hour,
  agent id, model name) and sanitized quota snapshot fields defined in `packages/protocol/src/quota.ts` (numeric windows/balances, closed enums, opaque HMAC `acct:<16 hex>` or `slot:<name>` keys, and short safe labels). Never add prompts, paths, project names, session ids, emails, raw account ids, or API keys to anything that leaves the machine.
- Cloudflare credentials, Apple signing, npm Trusted Publishing, branch protection, and merging are owner steps.
  Prepare the change and the exact command; do not run deploys or publish.
- Changes under `apps/macos/Snorlax/` must pass `./apps/macos/verify-ui.sh --out <tmp-dir>` with the rendered `@2x` screenshots inspected before deleting `<tmp-dir>` (`SnorlaxWidget/` is not rendered by `verify-ui.sh`); after installing a live build, run `--live --out <tmp-dir>` when Screen Recording permission is available and remove `<tmp-dir>` after inspection because live captures contain local usage data.

## Project-Specific Commands

This is a pnpm workspace TypeScript monorepo. The pnpm version is pinned in the root `package.json`
`packageManager` field (corepack and CI resolve it automatically). The root `package.json` is itself a private
workspace project — it publishes nothing and holds the `pnpm -r` shortcuts. Node comes from `.node-version`.

```bash
# Install local Git hooks (pre-commit repository checks, pre-push blocks direct pushes to main):
./scripts/install-git-hooks.sh

# Install dependencies from the committed lockfile (CI does the same with --frozen-lockfile):
pnpm install

# After adding or changing a dependency, refresh the lockfile and commit it:
pnpm install

# Aggregate gate: format:check, duplicates, build, lint, knip, knip:production, typecheck, test:
pnpm run check

# Pending change records (CI runs it before the aggregate gate; gh-repo-checks v1.4.0 or later):
gh repo-checks release-plan

# Individual gates (run in every workspace package that defines them):
pnpm run format        # or format:check
pnpm run build
pnpm run lint          # vp lint: oxlint with type-aware rules and TypeScript diagnostics
pnpm run knip          # or knip:production
pnpm run typecheck
pnpm run test

# Work on one package (add ... after the name to include its workspace dependencies):
pnpm --filter @rivus/snorlax run test

# Record a release note for changed packages. Non-interactive form (works without a terminal):
pnpm changeset add --patch @rivus/snorlax -m "Update runtime dependencies."
# Interactive prompt (needs a terminal); preview with `pnpm changeset status --verbose`:
pnpm changeset

# Repository, PR/MR title and description checks:
gh repo-checks repository
gh repo-checks pr-title "docs: update project template"
gh repo-checks pr-body pr-body.md

# macOS UI worst-case @2x render + pixel-rail assertions (inspect PNGs before deleting $OUT):
OUT=$(mktemp -d); ./apps/macos/verify-ui.sh --out "$OUT"   # then inspect and `rm -rf "$OUT"`
OUT=$(mktemp -d); ./apps/macos/verify-ui.sh --live --out "$OUT"   # live window capture; then inspect and `rm -rf "$OUT"`

# GitHub repository setup dry run:
gh repo-checks protect --repo OWNER/REPO
```

Workspace members are listed in `pnpm-workspace.yaml`. Publishable packages live under `packages/`;
`scripts/` is the private `repo-scripts` package for repository automation written in TypeScript and run directly
by Node. Shared dependency versions live in the `pnpm-workspace.yaml` catalog, referenced as `catalog:`;
`catalogMode: strict` makes `pnpm add` of an already-cataloged package at an off-catalog version fail, but it does
not police hand-edited manifests, so keep shared versions in the catalog deliberately. Changesets in
`.changeset/` drive releases, configured in `.changeset/config.json`. Every package defines the `build`,
`lint`, `typecheck`, `test`, `format` and `format:check` scripts that the root shortcuts call.
`docs/development/release.md` is the release runbook.

Do not claim implementation work is complete until the relevant commands pass, or until skipped commands are explained with concrete blockers.

## Development Workflow

For non-trivial changes:

1. Understand the requested behavior, affected domain concepts, ownership boundaries, and data flow.
2. Check the Change Design Gate in `CONTRIBUTING.md`. Bugfixes and routine changes need only a clear PR/MR summary and validation. For larger changes that meet the gate, write or review the active Plan in `docs/plans/` before implementing, and do not start a Plan that is blocked on an unresolved decision.
3. Keep the implementation scoped to the task and nearby code.
4. Update tests and documentation when behavior, public contracts, or workflow expectations change.
5. Ensure local Git hooks are installed for the checkout when practical.
6. Run repository checks, title checks, and project-specific validation gates.
7. For a newly created GitHub repository, configure branch protection with `gh repo-checks protect --repo OWNER/REPO --check check --apply` (add `--approvals 0` for a single maintainer) using an admin-authorized account.
8. If this change completes an active Plan, retire it in the final PR/MR per [`docs/AGENTS.md` §4](docs/AGENTS.md#4-retiring-a-plan).
9. Open or update the PR/MR with a summary of what changed and why, the exact validation and skipped gates, and any risks.

## Releases

- A PR that changes what a published package ships (source, manifest, build config) or the lockfile includes a
  changeset under `.changeset/`. Create it with `pnpm changeset`, or write the file directly (format in
  `CONTRIBUTING.md`). Changesets are not CI-enforced; adding one is the maintainer's call. Name only published
  packages: `gh repo-checks release-plan` (run in CI) rejects a changeset that names a private package such as
  `@rivus/snorlax-protocol`. While `@rivus/snorlax` is 0.x, a breaking change takes `minor`; the same check rejects
  a `major` record unless `.github/repo-checks.conf` lists `allow-major @rivus/snorlax`.
- Never bump versions, edit generated `CHANGELOG.md` files, create release tags, or publish by hand. Every push to
  `main` runs the one Release workflow (`publish.yml`): while changesets are pending it opens or updates the
  draft version PR, and once a merged version PR has consumed them it publishes and tags and releases each
  package. Follow `docs/development/release.md`.
- Workspace dependencies between packages use `workspace:*`; pnpm replaces them with exact versions when packing.

## Repository Architecture

- Organize code by domain boundaries, layer boundaries, and test boundaries before mechanical one-file-per-export preferences.
- Put unit tests next to the code they test (for TypeScript, `foo.test.ts` beside `foo.ts`; other languages follow their own convention). Integration tests, which cross modules, run a built artifact, or go through an external boundary such as HTTP or a database, live in the package's `test/` directory, with shared fixtures under `test/fixtures/`.
- Keep domain rules, application services, infrastructure adapters, UI/CLI entrypoints, persistence, and test fixtures separated when those responsibilities exist.
- JavaScript or TypeScript projects take shared lint, format, and `tsconfig` rules from the `PerfectPan/lint-config` repository; see its README. Extend those shared configs instead of copying them. Workspace `vite.config.ts` files must not relax shared `@perfectpan/lint-config/vite-plus` rules (`scripts/vite-config-policy.test.ts` enforces this).
- Do not introduce a shared abstraction unless it removes real duplication, clarifies a boundary, or matches an existing project pattern.
- When a file starts mixing multiple responsibilities or layers, split by responsibility rather than by arbitrary size.

## Documentation

- Read [`docs/AGENTS.md`](docs/AGENTS.md) before writing non-code knowledge: adding or changing a file under `docs/`, choosing between a doc and a `Why:` comment, or retiring a Plan.
- Keep `README.md` focused on orientation, quick start, and current user-facing behavior.
- Use `CONTRIBUTING.md` for contribution workflow.
- Use `docs/plans/` for active implementation plans while non-trivial work is in flight, and retire completed plans when code lands.
- Record user-facing changes with changesets (`.changeset/*.md`) in the same PR; do not edit generated changelogs or add a hand-written root `CHANGELOG.md`.
- When behavior, configuration, commands, APIs, deployment, or architecture change, update the relevant docs in the same PR/MR or explain why no docs changed.

## AI Delivery Workflow

When an AI agent completes implementation work:

1. Inspect `git status --short --branch`.
2. Verify generated files, secrets, machine paths, and build artifacts are not staged.
3. Run the required verification gates and record the exact commands.
4. Commit pending changes with a concise conventional commit message.
5. Push the branch and verify the remote head.
6. Create or reuse a GitHub Pull Request when the task is not landing directly on `main`.
7. Include a delivery summary with what changed and why, validation, and remaining risks.

## Review Evidence

- PR/MR titles must be English and follow `type(scope): summary`, including bot-generated release and dependency PRs such as `chore(release): version packages`; use `gh repo-checks pr-title` to verify them.
- PR/MR descriptions must have a Summary (what changed and why) and a Validation section (exact commands and results, skipped gates with reasons); add Risks when there are any. Do not add agent attribution lines such as "Generated with <tool>". Verify the body with `gh repo-checks pr-body` before opening or updating the PR/MR. Bot-opened PRs are exempt from the description check, not the title check.
- If a claim depends on logs, screenshots, package output, deployed behavior, or generated artifacts, attach or link the evidence in the PR/MR.
- Update the PR/MR description after substantial code changes, review-driven revisions, rebases that change behavior, or validation reruns.
- Keep GitHub PR and GitLab MR templates in sync if the project uses both hosting styles.

## Git

- Branch names should be short and descriptive, such as `feat/release-source`.
- Commit messages should be concise and use conventional prefixes when they fit.
- Signed commits are preferred when local git signing is configured.
- Do not rewrite or discard user changes unless explicitly requested.

## Publish Safety Check

Before pushing public-facing or package-facing changes, scan for accidental private references. Adjust globs for the project stack:

```bash
rg --hidden --no-ignore -n "private-token|secret|internal-domain.example|HOME_PATH_PLACEHOLDER" . \
  --glob '!.git/**' \
  --glob '!.omx/**' \
  --glob '!**/node_modules/**' \
  --glob '!**/dist/**' \
  --glob '!/AGENTS.md' \
  --glob '!/CONTRIBUTING.md' \
  --glob '!/SECURITY.md'
```
