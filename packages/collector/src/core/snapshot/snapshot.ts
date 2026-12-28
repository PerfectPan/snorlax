import { addDays, format, startOfDay, subDays } from "date-fns";
import { tz, TZDate } from "@date-fns/tz";

import type {
  BreakdownEntry,
  ByAgentEntry,
  ByDeviceEntry,
  ByModelEntry,
  DailyEntry,
  DeviceQuota,
  HourlyEntry,
  HourlyProfileEntry,
  Snapshot,
  SyncState,
  WindowTotal
} from "@rivus/snorlax-protocol";

import type { BucketRow, RemoteBucketRow, RemoteDeviceRow, SnapshotBucket } from "../buckets/buckets.ts";

export interface BuildSnapshotInput {
  readonly now: number;
  /** IANA time zone of the device that shows the snapshot; days follow it. */
  readonly timeZone: string;
  readonly thisDevice: { readonly id: string; readonly name: string | null };
  readonly buckets: readonly BucketRow[];
  readonly remoteBuckets: readonly RemoteBucketRow[];
  readonly remoteDevices: readonly RemoteDeviceRow[];
  readonly lastScanAt: number | null;
  readonly failuresByAgent: Record<string, number>;
  /** The sync attempt this snapshot records. `paired` is derived from `state`. */
  readonly sync: { readonly state: SyncState; readonly at: string | null };
  readonly quotas?: readonly DeviceQuota[];
  readonly deviceQuotas?: readonly DeviceQuota[];
}

type FullWindowTotal = { -readonly [K in keyof WindowTotal]-?: number };

interface WindowSums {
  today: FullWindowTotal;
  last7d: FullWindowTotal;
  last30d: FullWindowTotal;
  last180d: FullWindowTotal;
}

const emptyTotal = (): FullWindowTotal => ({
  tokens: 0,
  inputTokens: 0,
  outputTokens: 0,
  cacheReadTokens: 0,
  cacheWriteTokens: 0,
  reasoningTokens: 0,
  costUsd: 0,
  requests: 0,
  sessions: 0,
  unpricedRequests: 0,
  timedOutputTokens: 0,
  durationMs: 0,
  timedRequests: 0
});

const emptyWindowSums = (): WindowSums => ({
  today: emptyTotal(),
  last7d: emptyTotal(),
  last30d: emptyTotal(),
  last180d: emptyTotal()
});

interface Windows {
  readonly dayStart: number;
  readonly dayEnd: number;
  readonly last7dStart: number;
  readonly last30dStart: number;
  readonly historyStart: number;
}

const windowsOf = (now: number, timeZone: string): Windows => {
  const inZone = tz(timeZone);
  const today = startOfDay(now, { in: inZone });
  return {
    dayStart: +today,
    dayEnd: +addDays(today, 1),
    last7dStart: +subDays(today, 6),
    last30dStart: +subDays(today, 29),
    historyStart: +subDays(today, 179)
  };
};

/** `tokens` is `inputTokens + outputTokens` in the kit convention. */
const tokensOf = (bucket: SnapshotBucket): number => bucket.inputTokens + bucket.outputTokens;

const compareText = (a: string, b: string): number => (a < b ? -1 : a > b ? 1 : 0);

const addBucket = (total: FullWindowTotal, bucket: SnapshotBucket): void => {
  total.tokens += tokensOf(bucket);
  total.inputTokens += bucket.inputTokens;
  total.outputTokens += bucket.outputTokens;
  total.cacheReadTokens += bucket.cacheReadTokens;
  total.cacheWriteTokens += bucket.cacheWriteTokens;
  total.reasoningTokens += bucket.reasoningTokens;
  total.costUsd += bucket.costUsd;
  total.requests += bucket.requests;
  total.sessions += bucket.sessionsStarted;
  total.unpricedRequests += bucket.unpricedRequests;
  total.timedOutputTokens += bucket.timedOutputTokens;
  total.durationMs += bucket.durationMs;
  total.timedRequests += bucket.timedRequests;
};

const addToWindows = (sums: WindowSums, bucket: SnapshotBucket, windows: Windows): void => {
  const at = bucket.hour * 1000;
  if (at >= windows.dayEnd) {
    return;
  }
  if (at >= windows.dayStart) {
    addBucket(sums.today, bucket);
  }
  if (at >= windows.last7dStart) {
    addBucket(sums.last7d, bucket);
  }
  if (at >= windows.last30dStart) {
    addBucket(sums.last30d, bucket);
  }
  if (at >= windows.historyStart) {
    addBucket(sums.last180d, bucket);
  }
};

const sumWindows = (buckets: readonly SnapshotBucket[], windows: Windows): WindowSums => {
  const sums = emptyWindowSums();
  for (const bucket of buckets) {
    addToWindows(sums, bucket, windows);
  }
  return sums;
};

interface Series {
  daily: DailyEntry[];
  hourlyToday: HourlyEntry[];
  hourlyProfile30d: HourlyProfileEntry[];
}

const seriesOf = (buckets: readonly SnapshotBucket[], windows: Windows, timeZone: string): Series => {
  const inZone = tz(timeZone);
  const today = startOfDay(windows.dayStart, { in: inZone });
  const byDay = new Map<number, { tokens: number; costUsd: number; requests: number; unpricedRequests: number }>();
  const byHour = new Map<number, { tokens: number; costUsd: number; requests: number }>();
  const profile: HourlyProfileEntry[] = Array.from({ length: 24 }, (_, hourOfDay) => ({
    hourOfDay,
    tokens: 0,
    costUsd: 0,
    requests: 0
  }));
  for (const bucket of buckets) {
    const at = bucket.hour * 1000;
    const tokens = tokensOf(bucket);
    const day = +startOfDay(at, { in: inZone });
    if (day >= windows.historyStart && day < windows.dayEnd) {
      const daily = byDay.get(day) ?? { tokens: 0, costUsd: 0, requests: 0, unpricedRequests: 0 };
      daily.tokens += tokens;
      daily.costUsd += bucket.costUsd;
      daily.requests += bucket.requests;
      daily.unpricedRequests += bucket.unpricedRequests;
      byDay.set(day, daily);
    }
    if (at >= windows.last30dStart && at < windows.dayEnd) {
      const slot = profile[new TZDate(at, timeZone).getHours()];
      if (slot !== undefined) {
        slot.tokens += tokens;
        slot.costUsd += bucket.costUsd;
        slot.requests += bucket.requests;
      }
    }
    if (day === windows.dayStart) {
      const hourly = byHour.get(bucket.hour) ?? { tokens: 0, costUsd: 0, requests: 0 };
      hourly.tokens += tokens;
      hourly.costUsd += bucket.costUsd;
      hourly.requests += bucket.requests;
      byHour.set(bucket.hour, hourly);
    }
  }
  const daily: DailyEntry[] = [];
  for (let back = 179; back >= 0; back -= 1) {
    const day = +subDays(today, back);
    const entry = byDay.get(day) ?? { tokens: 0, costUsd: 0, requests: 0, unpricedRequests: 0 };
    daily.push({ date: format(new TZDate(day, timeZone), "yyyy-MM-dd"), ...entry });
  }
  const hourlyToday = [...byHour.entries()]
    .map(([hour, entry]): HourlyEntry => ({
      hour: format(new TZDate(hour * 1000, timeZone), "yyyy-MM-dd'T'HH:mm:ssXXX"),
      ...entry
    }))
    .sort((a, b) => a.hour.localeCompare(b.hour));
  return { daily, hourlyToday, hourlyProfile30d: profile };
};

const groupEntries = <K extends string>(
  history: readonly SnapshotBucket[],
  windows: Windows,
  keyOf: (bucket: SnapshotBucket) => K
): ({ key: K } & WindowSums)[] => {
  const groups = new Map<K, WindowSums>();
  const active30d = new Set<K>();
  for (const bucket of history) {
    const at = bucket.hour * 1000;
    const key = keyOf(bucket);
    let entry = groups.get(key);
    if (entry === undefined) {
      entry = emptyWindowSums();
      groups.set(key, entry);
    }
    addToWindows(entry, bucket, windows);
    if (at >= windows.last30dStart && at < windows.dayEnd) {
      active30d.add(key);
    }
  }
  return [...active30d].flatMap((key) => {
    const entry = groups.get(key);
    return entry === undefined ? [] : [{ key, ...entry }];
  });
};

const breakdownOf = (history: readonly SnapshotBucket[], windows: Windows): BreakdownEntry[] => {
  const tree = new Map<string, Map<string, Map<string, WindowSums>>>();
  for (const bucket of history) {
    let byAgent = tree.get(bucket.deviceId);
    if (byAgent === undefined) {
      byAgent = new Map();
      tree.set(bucket.deviceId, byAgent);
    }
    let byModel = byAgent.get(bucket.agent);
    if (byModel === undefined) {
      byModel = new Map();
      byAgent.set(bucket.agent, byModel);
    }
    let sums = byModel.get(bucket.model);
    if (sums === undefined) {
      sums = emptyWindowSums();
      byModel.set(bucket.model, sums);
    }
    addToWindows(sums, bucket, windows);
  }
  const entries: BreakdownEntry[] = [];
  for (const deviceId of [...tree.keys()].sort(compareText)) {
    const byAgent = tree.get(deviceId);
    if (byAgent === undefined) {
      continue;
    }
    for (const agent of [...byAgent.keys()].sort(compareText)) {
      const byModel = byAgent.get(agent);
      if (byModel === undefined) {
        continue;
      }
      for (const model of [...byModel.keys()].sort(compareText)) {
        const sums = byModel.get(model);
        if (sums !== undefined) {
          entries.push({ deviceId, agent, model, ...sums });
        }
      }
    }
  }
  return entries;
};

/**
 * Builds the snapshot from the ledger's rows. A bucket belongs to the local day
 * and hour that contain its UTC start hour; `daily` covers the last 180 local days including today,
 * `hourlyToday` the local hours of today, and `hourlyProfile30d` the 24 local hours over the last 30
 * days, all in `timeZone`. `byAgent` and `byModel` list entries active in the 30-day window (with
 * `last180d` totals from the full 180-day history); `breakdown` covers every `(deviceId, agent, model)`
 * tuple seen in the 180-day history.
 */
export function buildSnapshot(input: BuildSnapshotInput): Snapshot {
  const windows = windowsOf(input.now, input.timeZone);
  const all: SnapshotBucket[] = [
    ...input.buckets.map((bucket): SnapshotBucket => ({ ...bucket, deviceId: input.thisDevice.id })),
    ...input.remoteBuckets.map((bucket): SnapshotBucket => ({
      deviceId: bucket.deviceId,
      hour: bucket.hour,
      agent: bucket.agent,
      model: bucket.model,
      inputTokens: bucket.inputTokens,
      cacheReadTokens: bucket.cacheReadTokens,
      cacheWriteTokens: bucket.cacheWriteTokens,
      outputTokens: bucket.outputTokens,
      reasoningTokens: bucket.reasoningTokens,
      requests: bucket.requests,
      sessionsStarted: bucket.sessionsStarted,
      costUsd: bucket.costUsd,
      unpricedRequests: bucket.unpricedRequests,
      timedOutputTokens: bucket.timedOutputTokens,
      durationMs: bucket.durationMs,
      timedRequests: bucket.timedRequests
    }))
  ];
  // A bucket after today (a clock running ahead) is in no window, so it must not open an agent, model,
  // or breakdown group that reads 0 in every window.
  const history = all.filter(
    (bucket) => bucket.hour * 1000 >= windows.historyStart && bucket.hour * 1000 < windows.dayEnd
  );
  const totals = sumWindows(history, windows);
  const byAgent: ByAgentEntry[] = groupEntries(history, windows, (bucket) => bucket.agent).map((group) => ({
    agent: group.key,
    today: group.today,
    last7d: group.last7d,
    last30d: group.last30d,
    last180d: group.last180d
  }));
  const byModel: ByModelEntry[] = groupEntries(history, windows, (bucket) => bucket.model).map((group) => ({
    model: group.key,
    today: group.today,
    last7d: group.last7d,
    last30d: group.last30d,
    last180d: group.last180d
  }));
  const buildDeviceEntry = (
    deviceId: string,
    name: string | null,
    isThisDevice: boolean,
    lastPushAt: number | null
  ): ByDeviceEntry => {
    const own = history.filter((bucket) => bucket.deviceId === deviceId);
    return {
      deviceId,
      name,
      isThisDevice,
      lastPushAt: lastPushAt === null ? null : new Date(lastPushAt).toISOString(),
      ...sumWindows(own, windows),
      ...seriesOf(own, windows, input.timeZone)
    };
  };
  // `GET /v1/devices` includes this device. Its `lastPushAt` fills the local row; the row itself is not
  // listed again among the other devices. Revoked devices stay: R11 keeps their uploaded usage, and the
  // existing byDevice fields already describe them.
  const self = input.remoteDevices.find((device) => device.id === input.thisDevice.id);
  const byDevice: ByDeviceEntry[] = [
    buildDeviceEntry(input.thisDevice.id, input.thisDevice.name, true, self?.lastPushAt ?? null),
    ...input.remoteDevices
      .filter((device) => device.id !== input.thisDevice.id)
      .map((device) => buildDeviceEntry(device.id, device.name, false, device.lastPushAt))
  ];
  const { daily, hourlyToday, hourlyProfile30d } = seriesOf(history, windows, input.timeZone);
  const breakdown = breakdownOf(history, windows);
  const snapshot: Snapshot = {
    schemaVersion: 1,
    generatedAt: new Date(input.now).toISOString(),
    timeZone: input.timeZone,
    totals,
    byAgent,
    byModel,
    byDevice,
    daily,
    hourlyToday,
    hourlyProfile30d,
    breakdown,
    status: {
      lastScanAt: input.lastScanAt === null ? null : new Date(input.lastScanAt).toISOString(),
      sync: { state: input.sync.state, at: input.sync.at },
      failuresByAgent: input.failuresByAgent,
      // A failed sync still means the device is paired. Revoked and unpaired do not.
      paired: input.sync.state === "ok" || input.sync.state === "failed"
    }
  };
  if (input.quotas !== undefined && input.quotas.length > 0) {
    if (input.deviceQuotas !== undefined && input.deviceQuotas.length > 0) {
      return { ...snapshot, quotas: [...input.quotas], deviceQuotas: [...input.deviceQuotas] };
    }
    return { ...snapshot, quotas: [...input.quotas] };
  }
  return snapshot;
}
