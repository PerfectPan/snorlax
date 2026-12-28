import type { QuotaCommandResult } from "@rivus/snorlax-protocol";
import { Argument, Flag } from "effect/cli";
import { Effect, Option } from "effect";

import { quotaListFlow, quotaRemoveFlow, quotaSetFlow, quotaToggleFlow, QuotaUsage } from "./flow.ts";

const QUOTA_ACTIONS = new Set(["list", "set", "remove", "enable", "disable"]);

const humanQuotaResult = (result: QuotaCommandResult): string => {
  if (result.targets.length === 0) {
    return "no quota targets configured\n";
  }
  const lines = result.targets.map((target) => {
    const slot = target.slot === null ? "" : ` slot=${target.slot}`;
    const region = target.region === null ? "" : ` region=${target.region}`;
    const label = target.label === null ? "" : ` label=${target.label}`;
    const key = target.kind === "api" ? ` key=${target.hasKey ? "available" : "missing"}` : "";
    return `${target.provider} (${target.kind}) ${target.enabled ? "enabled" : "disabled"}${slot}${region}${label}${key}`;
  });
  return `${lines.join("\n")}\n`;
};

/** `snorlax quota list|set|remove|enable|disable`. */
export const quotaCommand = {
  name: "quota",
  description: "configure account quota and balance targets (list, set, remove, enable, disable)",
  flags: {
    action: Argument.String("action").pipe(Argument.withDescription("list | set | remove | enable | disable")),
    provider: Flag.String("provider").pipe(Flag.optional, Flag.withDescription("zhipu | deepseek | codex | agy")),
    slot: Flag.String("slot").pipe(
      Flag.optional,
      Flag.withDescription("slot name for API-key accounts (default: default)")
    ),
    region: Flag.String("region").pipe(Flag.optional, Flag.withDescription("cn | global (zhipu only)")),
    label: Flag.String("label").pipe(Flag.optional, Flag.withDescription("optional short safe label (no email/path)"))
  },
  run: (input: {
    readonly action: string;
    readonly provider: Option.Option<string>;
    readonly slot: Option.Option<string>;
    readonly region: Option.Option<string>;
    readonly label: Option.Option<string>;
  }) => {
    const provider = Option.getOrUndefined(input.provider);
    const slot = Option.getOrUndefined(input.slot);
    const region = Option.getOrUndefined(input.region);
    const label = Option.getOrUndefined(input.label);

    const effect = (() => {
      if (input.action === "list") {
        return quotaListFlow;
      }
      if (!QUOTA_ACTIONS.has(input.action)) {
        return Effect.fail(
          new QuotaUsage({
            message: `unknown quota action "${input.action}"; expected list, set, remove, enable, or disable`
          })
        );
      }
      if (provider === undefined || provider === "") {
        return Effect.fail(new QuotaUsage({ message: `--provider is required for \`quota ${input.action}\`` }));
      }
      if (input.action === "set") {
        return quotaSetFlow({ provider, slot, region, label });
      }
      if (input.action === "remove") {
        return quotaRemoveFlow({ provider, slot });
      }
      return quotaToggleFlow({ provider, enabled: input.action === "enable", label });
    })();

    return Effect.map(effect, (payload) => ({
      payload,
      human: humanQuotaResult(payload)
    }));
  }
};
