import type { Status } from "@rivus/snorlax-protocol";
import { Effect } from "effect";

import { statusFlow } from "./flow.ts";

const quotaSummaryValue = (quota: NonNullable<Status["quotas"]>[number]): string => {
  if (quota.status !== "ok") {
    return quota.status;
  }
  const firstWin = quota.windows[0];
  if (firstWin?.remainingPercent != null) {
    return `${Math.round(firstWin.remainingPercent)}%`;
  }
  const balances = quota.balances
    .filter((b) => b.remaining != null)
    .map((b) => `${b.remaining}${b.unit}`)
    .join("/");
  if (balances !== "") {
    return balances;
  }
  return "ok";
};

const humanStatus = (payload: Status): string =>
  [
    `snorlax ${payload.version}`,
    `data directory: ${payload.dataDir}`,
    `device: ${payload.device.name ?? "(unnamed)"} (${payload.device.id ?? "no id yet"})`,
    `last scan: ${payload.lastScanAt ?? "never"}`,
    `sync: ${payload.sync.state}${payload.sync.at === null ? "" : ` at ${payload.sync.at}`}`,
    `decode failures: ${
      Object.keys(payload.failuresByAgent).length === 0
        ? "none"
        : Object.entries(payload.failuresByAgent)
            .map(([agent, count]) => `${agent}=${count}`)
            .join(" ")
    }`,
    `agents: ${payload.agents.map((agent) => `${agent.agent}=${agent.status}`).join(" ")}`,
    ...(payload.quotas !== undefined && payload.quotas.length > 0
      ? [
          `quotas: ${payload.quotas
            .map((quota) => `${quota.provider}(${quota.accountKey})=${quotaSummaryValue(quota)}`)
            .join(" ")}`
        ]
      : []),
    ...(payload.pricingChanged
      ? [
          "pricing: the pricing table changed; run snorlax rebuild --days 180 to reprice surviving logs from the last 180 days",
          "note: hours whose source logs were deleted keep their recorded usage unless --prune is passed; rescanned hours replace local and synced totals"
        ]
      : [])
  ].join("\n");

/**
 * `snorlax status`: version, data directory, device, last scan and sync, detected agents, and whether
 * the pricing table changed since the stored costs were priced.
 */
export const statusCommand = {
  name: "status",
  description: "version, data directory, device, last scan and sync, decode failures, detected agents",
  flags: {},
  run: () => Effect.map(statusFlow, (payload) => ({ payload, human: `${humanStatus(payload)}\n` }))
};
