/**
 * Companion packages whose versions must follow the installed vite-plus exactly: vite-plus ships its
 * toolchain in lockstep (`npm view vite-plus@<version> dependencies`), and renovate.json disables
 * standalone updates for them, so a leftover pin breaks installs or strict peer checks.
 */
const FOLLOWS_VITE_PLUS = ["vite"] as const;

/** One pnpm-workspace.yaml catalog, as `pnpm config get catalog --json` reports it. */
export type CatalogVersions = Readonly<Record<string, string>>;

/** The parts of the installed vite-plus manifest that this module reads. */
export interface PackageManifest {
  version?: string;
  dependencies?: Record<string, string>;
}

/** Catalog entries that disagree with what the installed vite-plus depends on, each with the fix in the message. */
export function toolchainMismatches(catalog: CatalogVersions, vitePlus: PackageManifest): string[] {
  return FOLLOWS_VITE_PLUS.flatMap((name) => {
    const required = vitePlus.dependencies?.[name] ?? "(none)";
    const actual = catalog[name] ?? "(missing)";
    return actual === required
      ? []
      : [
          `pnpm-workspace.yaml catalog entry ${name} is "${actual}", but the installed vite-plus ${vitePlus.version} ` +
            `depends on "${required}"; set the catalog entry to "${required}" and run pnpm install`
        ];
  });
}
