# snorlax

Snorlax eats 400 kg a day. snorlax counts what your coding agents eat: the tokens, cache hit rate, generation
speed (`tok/s`), requests and cost of Claude Code, Codex, Gemini CLI, Grok, DeepSeek Harness, ZCode, opencode and
Pi, added up across every machine you use, on the macOS menu bar, in the Field Meter console window, and in
desktop widgets.

Status: `@rivus/snorlax` is published on npm with OIDC Trusted Publishing; current invariants and boundaries live
in [architecture](docs/architecture/overview.md), [design system](DESIGN.md), and
[validation scope](docs/development/validation.md).

## How it works

```text
each machine
  agent logs (read only) -> collector (Node CLI, run every 5 minutes)
                         -> local ledger: usage per UTC hour, agent and model
                         -> snapshot.json -> menu bar app and desktop widget (Swift)
                         -> your Cloudflare Worker + D1 <- the other machines
```

- **Non-invasive.** The collector only reads the files the agents already write. It installs no hooks or plugins
  and changes no agent configuration. Log decoding comes from
  [`@rivus/agent-kit`](https://github.com/PerfectPan/agent-kit).
- **Numbers only.** What leaves a machine is hourly totals keyed by device, agent and model name, plus optional
  sanitized account quota snapshots (`acct:<16 hex>` HMAC fingerprints or slot names, numeric windows/balances).
  Prompts, paths, project names, session ids, emails and API keys stay local.
- **Account quotas & balances.** Track Zhipu GLM Coding Plan windows, Codex rate limits, DeepSeek balances, and
  Antigravity CLI quotas via `snorlax quota list|set|remove|enable|disable` (API keys sent over `stdin` into the OS
  keychain) and `snorlax refresh --quota`. Background refreshes only probe upstream when agent activity or a window
  reset warrants it.
- **Your own backend.** Sync goes through a Worker deployed to your Cloudflare account. Without one, snorlax works
  on a single machine. Any service that implements the same HTTP interface can replace it.
- **Linux too.** On Linux machines the collector runs headless and only uploads. Install and the systemd timer are described in [docs/guides/linux.md](docs/guides/linux.md). Pairing a machine is described in [docs/guides/pairing.md](docs/guides/pairing.md).
- **Optional custom prices.** Models outside the bundled LiteLLM snapshot stay unpriced by default. To price private or gateway models on a machine, create `<data>/prices.json` mapping model names to a bundled model alias (for example `"my-gateway/sonnet": "claude-sonnet-4-5"`), USD-per-million-token rates (`{ "input": 2, "output": 8 }`, with optional `rename`), or an alias/rename object (`{ "rename": "claude-sonnet-4-5" }` or `{ "rename": "canonical-flash", "alias": "claude-sonnet-4-5" }`) to normalize logged model names into canonical bucket names, then run `snorlax rebuild --days 180`.

## Repository layout

```text
packages/protocol/   zod definitions shared by the collector, the Worker and the generated Swift types
packages/collector/  the `snorlax` CLI (npm `@rivus/snorlax`)
packages/worker/     Cloudflare Worker and D1 migrations
apps/macos/          menu bar app, desktop widget and the SnorlaxKit Swift package
```

## Development

The repository is a pnpm workspace created from
[PerfectPan/project-template-pnpm](https://github.com/PerfectPan/project-template-pnpm). Commands, conventions and
project rules for contributors and coding agents are in [AGENTS.md](AGENTS.md) and
[CONTRIBUTING.md](CONTRIBUTING.md). Deploying a Worker is described in
[docs/guides/worker.md](docs/guides/worker.md). Pairing a machine is described in
[docs/guides/pairing.md](docs/guides/pairing.md).

```bash
./scripts/install-git-hooks.sh
pnpm install
pnpm run check
```

## License

GPL-3.0-only. See [LICENSE](LICENSE).

Snorlax is a trademark of Nintendo, Creatures and GAME FREAK. This project is not affiliated with or endorsed by
them and does not use their artwork.
