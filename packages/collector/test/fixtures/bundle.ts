import { spawn, spawnSync } from "node:child_process";
import { existsSync } from "node:fs";
import { tmpdir } from "node:os";
import { isAbsolute, join, relative, resolve } from "node:path";
import process from "node:process";
import { fileURLToPath } from "node:url";

/** The built CLI. `pnpm run check` builds before it tests; a bare `pnpm test` needs `pnpm run build` first. */
export const bundle = fileURLToPath(new URL("../../dist/snorlax.mjs", import.meta.url));

/** Where one bundle run lives. */
export interface BundleHome {
  /** The run's HOME: a directory under the system temporary directory. */
  readonly home: string;
  /** SNORLAX_HOME; `<home>/data` when omitted. Ignored when `omitSnorlaxHome` is set. */
  readonly dataDir?: string;
  /** Leave `SNORLAX_HOME` unset, so the data directory follows `XDG_DATA_HOME` or the platform default. */
  readonly omitSnorlaxHome?: boolean;
  /** The `launchctl` the run may start: a stub under the temporary directory, or by default a path that does not exist. */
  readonly launchctl?: string;
  /** The `systemctl` the run may start: a stub under the temporary directory, or by default a path that does not exist. */
  readonly systemctl?: string;
  /** `XDG_CONFIG_HOME` of the CLI process. Must be under the temporary directory. The systemd user manager does not use it. */
  readonly xdgConfigHome?: string;
  /** `XDG_DATA_HOME`. Must be under the temporary directory. */
  readonly xdgDataHome?: string;
  /** SNORLAX_OS, for the tests that pick the scheduler. */
  readonly os?: string;
  /** Written to stdin, then the stream is closed. Empty when omitted, so a read reaches EOF. */
  readonly input?: string;
  /**
   * `SNORLAX_SECURITY`. A stub under the temporary directory, or by default a path under HOME that does not
   * exist. A bundle run never starts `/usr/bin/security`.
   */
  readonly security?: string;
  /**
   * `SNORLAX_SECRET_TOOL`. A stub under the temporary directory, or by default a path under HOME that does not
   * exist. A bundle run never starts `secret-tool`.
   */
  readonly secretTool?: string;
  /** Extra environment entries. HOME, SNORLAX_HOME, SNORLAX_LAUNCHCTL and PATH stay as this helper sets them. */
  readonly extraEnv?: Readonly<Record<string, string>>;
}

const underTemporaryDirectory = (path: string): boolean => {
  const rel = relative(tmpdir(), resolve(path));
  return rel !== "" && !rel.startsWith("..") && !isAbsolute(rel);
};

/**
 * The whole environment of a bundle run; nothing of the caller's is inherited. launchd isolates by user, not by HOME,
 * and systemd's user manager is the caller's too, so a temporary HOME alone would still let `doctor`, `install` or
 * `uninstall` reach the real one. The same is true of the login keychain and libsecret: `security` and `secret-tool`
 * are always set here, to a stub or to a path that does not exist. Those paths, launchctl, systemctl and HOME must
 * be temporary.
 */
export const bundleEnv = (where: BundleHome): Record<string, string> => {
  const launchctl = where.launchctl ?? join(where.home, "no-launchctl");
  const systemctl = where.systemctl ?? join(where.home, "no-systemctl");
  const security = where.security ?? join(where.home, "no-security");
  const secretTool = where.secretTool ?? join(where.home, "no-secret-tool");
  const paths = [where.home, launchctl, systemctl, security, secretTool];
  if (where.xdgConfigHome !== undefined) {
    paths.push(where.xdgConfigHome);
  }
  if (where.xdgDataHome !== undefined) {
    paths.push(where.xdgDataHome);
  }
  for (const path of paths) {
    if (!underTemporaryDirectory(path)) {
      throw new Error(
        `a bundle run needs its HOME, launchctl, systemctl, security and secret-tool under ${tmpdir()}, got ${path}`
      );
    }
  }
  const env: Record<string, string> = {
    ...where.extraEnv,
    HOME: where.home,
    SNORLAX_LAUNCHCTL: launchctl,
    SNORLAX_SYSTEMCTL: systemctl,
    SNORLAX_SECURITY: security,
    SNORLAX_SECRET_TOOL: secretTool,
    PATH: "/usr/bin:/bin",
    SNORLAX_STRICT_PATH: where.extraEnv?.SNORLAX_STRICT_PATH ?? "1"
  };
  if (where.omitSnorlaxHome !== true) {
    env.SNORLAX_HOME = where.dataDir ?? join(where.home, "data");
  }
  if (where.xdgConfigHome !== undefined) {
    env.XDG_CONFIG_HOME = where.xdgConfigHome;
  }
  if (where.xdgDataHome !== undefined) {
    env.XDG_DATA_HOME = where.xdgDataHome;
  }
  if (where.os !== undefined) {
    env.SNORLAX_OS = where.os;
  }
  return env;
};

const requireBundle = (): void => {
  if (!existsSync(bundle)) {
    throw new Error(`${bundle} is missing; run "pnpm --filter @rivus/snorlax run build" first`);
  }
};

/** Runs the bundle to completion. */
export const runBundle = (args: readonly string[], where: BundleHome) => {
  requireBundle();
  return spawnSync(process.execPath, [bundle, ...args], {
    encoding: "utf8",
    env: bundleEnv(where),
    input: where.input ?? ""
  });
};

/**
 * Runs the bundle without blocking the event loop. A test that serves HTTP in-process needs this: `spawnSync`
 * would stall the server the child is calling.
 */
export const runBundleAsync = (args: readonly string[], where: BundleHome) => {
  requireBundle();
  return new Promise<{ status: number | null; stdout: string; stderr: string }>((resolve, reject) => {
    const child = spawn(process.execPath, [bundle, ...args], { env: bundleEnv(where) });
    const stdout: Buffer[] = [];
    const stderr: Buffer[] = [];
    child.stdout.on("data", (chunk: Buffer) => stdout.push(chunk));
    child.stderr.on("data", (chunk: Buffer) => stderr.push(chunk));
    child.on("error", reject);
    child.on("close", (status) =>
      resolve({
        status,
        stdout: Buffer.concat(stdout).toString("utf8"),
        stderr: Buffer.concat(stderr).toString("utf8")
      })
    );
    child.stdin.end(where.input ?? "");
  });
};

/** Starts the bundle with stdout and stderr piped, for tests that signal it or close its streams. */
export const spawnBundle = (args: readonly string[], where: BundleHome) => {
  requireBundle();
  return spawn(process.execPath, [bundle, ...args], { env: bundleEnv(where), stdio: ["ignore", "pipe", "pipe"] });
};
