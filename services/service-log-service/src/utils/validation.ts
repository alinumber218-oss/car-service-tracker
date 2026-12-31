import { z } from 'zod';

/** Largest odometer reading we accept (keeps values well inside PostgreSQL's INTEGER). */
export const MAX_MILEAGE = 10_000_000;

const uuidSchema = z.string().uuid();

/** Returns the value if it is a UUID, otherwise null (PostgreSQL would throw on a bad one). */
export function parseUuid(value: unknown): string | null {
  const result = uuidSchema.safeParse(value);
  return result.success ? result.data : null;
}

/** A real calendar date written as YYYY-MM-DD. */
export const isoDate = z
  .string()
  .regex(/^\d{4}-\d{2}-\d{2}$/, 'Use the format YYYY-MM-DD')
  .refine((value) => {
    const date = new Date(`${value}T00:00:00Z`);
    return !Number.isNaN(date.getTime()) && date.toISOString().slice(0, 10) === value;
  }, 'Not a real calendar date');
