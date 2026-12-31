import { vehicleOwnershipPath } from '@car-tracker/shared-types';

/**
 * What the ownership check can answer. The contract is in libs/shared-types/src/ownership.ts and is
 * verified on both sides by the tests.
 *   owned         the vehicle belongs to the token's user
 *   not-found     no such vehicle or someone else's (vehicle-service never says which)
 *   unauthorized  vehicle-service refused the token (our own check passed, so the two services are
 *                 probably configured with different JWT_ACCESS_SECRET values)
 *   unavailable   no usable answer: network error, timeout, 5xx, or a reply that breaks the contract
 */
export type OwnershipResult = 'owned' | 'not-found' | 'unauthorized' | 'unavailable';

export interface OwnershipOptions {
  baseUrl?: string;
  timeoutMs?: number;
}

const DEFAULT_TIMEOUT_MS = 3000;

/** Asks vehicle-service whether the user behind `authorization` (the whole "Bearer ..." header) owns the vehicle. */
export async function checkVehicleOwnership(
  vehicleId: string,
  authorization: string,
  options: OwnershipOptions = {},
): Promise<OwnershipResult> {
  const baseUrl = options.baseUrl ?? process.env.VEHICLE_SERVICE_URL;
  if (!baseUrl) return 'unavailable';
  try {
    const res = await fetch(new URL(vehicleOwnershipPath(vehicleId), baseUrl), {
      headers: { Authorization: authorization, Accept: 'application/json' },
      redirect: 'error',
      signal: AbortSignal.timeout(options.timeoutMs ?? DEFAULT_TIMEOUT_MS),
    });
    if (res.status === 404) return 'not-found';
    if (res.status === 401) return 'unauthorized';
    if (res.status === 200) {
      const body = (await res.json()) as { owned?: unknown };
      return body.owned === true ? 'owned' : 'unavailable';
    }
    return 'unavailable';
  } catch (err) {
    // eslint-disable-next-line no-console
    console.error('Ownership check failed:', (err as Error).message);
    return 'unavailable';
  }
}
