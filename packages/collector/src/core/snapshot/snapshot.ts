import { addDays, format, startOfDay, subDays } from "date-fns";
import { tz, TZDate } from "@date-fns/tz";

import type {
  ByAgentEntry,
  ByDeviceEntry,
  ByModelEntry,
  DailyEntry,
  HourlyEntry,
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
}

const emptyTotal = (): WindowTotal => ({
  tokens: 0,
  inputTokens: 0,
  outputTokens: 0,
  cacheReadTokens: 0,
  costUsd: 0,
  requests: 0,
  sessions: 0,
  unpricedRequests: 0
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

/**
 * Trailing reasoning-effort tiers appended by clients such as Antigravity CLI and DeepSeek Harness
 * (`-minimal`, `-low`, `-medium`, `-high`, `-xhigh`, optionally prefixed by `-tiered-`).
 * `byModel` folds these variants and casing differences into one lowercase base model row so
 * rankings stay readable without changing the raw model keys stored in the ledger or backend.
 */
const EFFORT_SUFFIX = /-(?:tiered-)?(?:minimal|low|medium|high|xhigh)$/;

const canonicalModel = (model: string): string => {
  const lower = model.toLowerCase();
  const stripped = lower.replace(EFFORT_SUFFIX, "");
  return stripped.length > 0 ? stripped : lower;
};

/** `tokens` is `inputTokens + outputTokens` in the kit convention. */
const tokensOf = (bucket: SnapshotBucket): number => bucket.inputTokens + bucket.outputTokens;

const addBucket = (total: WindowTotal, bucket: SnapshotBucket): void => {
  total.tokens += tokensOf(bucket);
  total.inputTokens += bucket.inputTokens;
  total.outputTokens += bucket.outputTokens;
  total.cacheReadTokens += bucket.cacheReadTokens;
  total.costUsd += bucket.costUsd;
  total.requests += bucket.requests;
  total.sessions += bucket.sessionsStarted;
  total.unpricedRequests += bucket.unpricedRequests;
};

const sumWindows = (
  buckets: readonly SnapshotBucket[],
  windows: Windows
): { today: WindowTotal; last7d: WindowTotal; last30d: WindowTotal } => {
  const today = emptyTotal();
  const last7d = emptyTotal();
  const last30d = emptyTotal();
  for (const bucket of buckets) {
    const at = bucket.hour * 1000;
    if (at >= windows.dayStart && at < windows.dayEnd) {
      addBucket(today, bucket);
    }
    if (at >= windows.last7dStart && at < windows.dayEnd) {
      addBucket(last7d, bucket);
    }
    if (at >= windows.last30dStart && at < windows.dayEnd) {
      addBucket(last30d, bucket);
    }
  }
  return { today, last7d, last30d };
};

const seriesOf = (
  buckets: readonly SnapshotBucket[],
  windows: Windows,
  timeZone: string
): { daily: DailyEntry[]; hourlyToday: HourlyEntry[] } => {
  const inZone = tz(timeZone);
  const today = startOfDay(windows.dayStart, { in: inZone });
  const byDay = new Map<number, { tokens: number; costUsd: number; requests: number; unpricedRequests: number }>();
  const byHour = new Map<number, number>();
  for (const bucket of buckets) {
    const at = bucket.hour * 1000;
    const day = +startOfDay(at, { in: inZone });
    if (day >= windows.historyStart && day < windows.dayEnd) {
      const daily = byDay.get(day) ?? { tokens: 0, costUsd: 0, requests: 0, unpricedRequests: 0 };
      daily.tokens += tokensOf(bucket);
      daily.costUsd += bucket.costUsd;
      daily.requests += bucket.requests;
      daily.unpricedRequests += bucket.unpricedRequests;
      byDay.set(day, daily);
    }
    if (day === windows.dayStart) {
      byHour.set(bucket.hour, (byHour.get(bucket.hour) ?? 0) + tokensOf(bucket));
    }
  }
  const daily: DailyEntry[] = [];
  for (let back = 179; back >= 0; back -= 1) {
    const day = +subDays(today, back);
    const entry = byDay.get(day) ?? { tokens: 0, costUsd: 0, requests: 0, unpricedRequests: 0 };
    daily.push({ date: format(new TZDate(day, timeZone), "yyyy-MM-dd"), ...entry });
  }
  const hourlyToday = [...byHour.entries()]
    .map((hour): HourlyEntry => ({
      hour: format(new TZDate(hour[0] * 1000, timeZone), "yyyy-MM-dd'T'HH:mm:ssXXX"),
      tokens: hour[1]
    }))
    .sort((a, b) => a.hour.localeCompare(b.hour));
  return { daily, hourlyToday };
};

const groupEntries = <K extends string>(
  buckets: readonly SnapshotBucket[],
  windows: Windows,
  keyOf: (bucket: SnapshotBucket) => K
): { key: K; today: WindowTotal; last7d: WindowTotal; last30d: WindowTotal }[] => {
  const groups = new Map<K, { today: WindowTotal; last7d: WindowTotal; last30d: WindowTotal }>();
  for (const bucket of buckets) {
    if (bucket.hour * 1000 < windows.last30dStart) {
      continue;
    }
    const key = keyOf(bucket);
    const entry = groups.get(key) ?? { today: emptyTotal(), last7d: emptyTotal(), last30d: emptyTotal() };
    groups.set(key, entry);
    const at = bucket.hour * 1000;
    if (at >= windows.dayStart && at < windows.dayEnd) {
      addBucket(entry.today, bucket);
    }
    if (at >= windows.last7dStart && at < windows.dayEnd) {
      addBucket(entry.last7d, bucket);
    }
    // The same window test `sumWindows` uses, so a bucket after today (a clock running ahead) cannot land
    // in a group's last30d while missing from the totals.
    if (at >= windows.last30dStart && at < windows.dayEnd) {
      addBucket(entry.last30d, bucket);
    }
  }
  return [...groups.entries()].map(([key, entry]) => ({ key, ...entry }));
};

/**
 * Builds the snapshot from the ledger's rows. A bucket belongs to the local day
 * and hour that contain its UTC start hour; `daily` covers the last 180 local days including today and
 * `hourlyToday` the local hours of today, both in `timeZone`. Entries appear only for agents, models and
 * devices with usage inside the 30-day window.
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
      unpricedRequests: bucket.unpricedRequests
    }))
  ];
  // A bucket after today (a clock running ahead) is in no window, so it must not open an agent or model group
  // that reads 0 in every window.
  const inWindow = all.filter(
    (bucket) => bucket.hour * 1000 >= windows.last30dStart && bucket.hour * 1000 < windows.dayEnd
  );
  const totals = sumWindows(inWindow, windows);
  const byAgent: ByAgentEntry[] = groupEntries(inWindow, windows, (bucket) => bucket.agent).map((group) => ({
    agent: group.key,
    today: group.today,
    last7d: group.last7d,
    last30d: group.last30d
  }));
  const byModel: ByModelEntry[] = groupEntries(inWindow, windows, (bucket) => canonicalModel(bucket.model)).map(
    (group) => ({
      model: group.key,
      today: group.today,
      last7d: group.last7d,
      last30d: group.last30d
    })
  );
  // `GET /v1/devices` includes this device. Its `lastPushAt` fills the local row; the row itself is not
  // listed again among the other devices. Revoked devices stay: R11 keeps their uploaded usage, and the
  // existing byDevice fields already describe them.
  const self = input.remoteDevices.find((device) => device.id === input.thisDevice.id);
  const byDevice: ByDeviceEntry[] = [
    {
      deviceId: input.thisDevice.id,
      name: input.thisDevice.name,
      isThisDevice: true,
      lastPushAt: self === undefined || self.lastPushAt === null ? null : new Date(self.lastPushAt).toISOString(),
      ...(() => {
        const own = inWindow.filter((bucket) => bucket.deviceId === input.thisDevice.id);
        return sumWindows(own, windows);
      })()
    },
    ...input.remoteDevices
      .filter((device) => device.id !== input.thisDevice.id)
      .map((device): ByDeviceEntry => {
        const own = inWindow.filter((bucket) => bucket.deviceId === device.id);
        return {
          deviceId: device.id,
          name: device.name,
          isThisDevice: false,
          lastPushAt: device.lastPushAt === null ? null : new Date(device.lastPushAt).toISOString(),
          ...sumWindows(own, windows)
        };
      })
  ];
  const history = all.filter(
    (bucket) => bucket.hour * 1000 >= windows.historyStart && bucket.hour * 1000 < windows.dayEnd
  );
  const { daily, hourlyToday } = seriesOf(history, windows, input.timeZone);
  return {
    schemaVersion: 1,
    generatedAt: new Date(input.now).toISOString(),
    timeZone: input.timeZone,
    totals,
    byAgent,
    byModel,
    byDevice,
    daily,
    hourlyToday,
    status: {
      lastScanAt: input.lastScanAt === null ? null : new Date(input.lastScanAt).toISOString(),
      sync: { state: input.sync.state, at: input.sync.at },
      failuresByAgent: input.failuresByAgent,
      // A failed sync still means the device is paired. Revoked and unpaired do not.
      paired: input.sync.state === "ok" || input.sync.state === "failed"
    }
  };
}
