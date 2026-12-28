import { Context, type Effect } from "effect";

/**
 * Stdin text read lazily by commands that accept secrets over stdin (`pair`, `quota set`).
 * `cli/run.ts` provides it: a test string on `CliEnv`, or `process.stdin` for the bundled CLI.
 */
export class CliStdin extends Context.Service<CliStdin, { readonly text: Effect.Effect<string> }>()(
  "snorlax/stdin/CliStdin"
) {}
