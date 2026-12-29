import * as z from "zod/mini";

const enoentSchema = z.object({ code: z.literal("ENOENT") });

/** The message of an unknown thrown value, for embedding in failure and log lines. */
export function errorMessage(error: unknown): string {
  return error instanceof Error ? error.message : String(error);
}

/** Whether an unknown thrown value is a Node `ENOENT` error. */
export function isEnoent(error: unknown): boolean {
  return z.safeParse(enoentSchema, error).success;
}
