/**
 * The ownership check between service-log-service (the caller) and vehicle-service (the provider):
 * "does this vehicle belong to the user whose access token I was given?"
 *
 *   GET /vehicles/:id/ownership      Authorization: Bearer <the user's access token, passed on unchanged>
 *   200 {"owned": true}              the vehicle exists and belongs to the token's user
 *   404 {"error": "Vehicle not found"}   no such vehicle, or it belongs to someone else (never says which)
 *   401 {"error": ...}               missing, malformed, forged or expired token
 *
 * BOTH services test against VEHICLE_OWNERSHIP_CONTRACT below, so a change on one side that the other
 * side does not follow turns a test red in the pipeline before anything is deployed.
 */
export interface VehicleOwnershipResponse {
  owned: true;
}

export const vehicleOwnershipPath = (vehicleId: string): string => `/vehicles/${vehicleId}/ownership`;

/** Who is calling. Each test maps the label to a real token (provider) or recognises it (consumer stub). */
export type OwnershipCaller = 'alice' | 'bob' | 'nobody' | 'forged';

export interface OwnershipContractCase {
  name: string;
  vehicleId: string;
  caller: OwnershipCaller;
  expect: { status: 200 | 401 | 404; body?: unknown };
}

/** Alice owns this vehicle; the provider test creates it with exactly this id. */
export const CONTRACT_VEHICLE_ID = '11111111-1111-4111-8111-111111111111';
/** Nobody owns this id. */
export const CONTRACT_UNKNOWN_VEHICLE_ID = '22222222-2222-4222-8222-222222222222';

export const VEHICLE_OWNERSHIP_CONTRACT: OwnershipContractCase[] = [
  { name: 'the owner', vehicleId: CONTRACT_VEHICLE_ID, caller: 'alice', expect: { status: 200, body: { owned: true } } },
  { name: "another user's vehicle", vehicleId: CONTRACT_VEHICLE_ID, caller: 'bob', expect: { status: 404, body: { error: 'Vehicle not found' } } },
  { name: 'a vehicle that does not exist', vehicleId: CONTRACT_UNKNOWN_VEHICLE_ID, caller: 'alice', expect: { status: 404, body: { error: 'Vehicle not found' } } },
  { name: 'an id that is not a UUID', vehicleId: 'not-a-uuid', caller: 'alice', expect: { status: 404, body: { error: 'Vehicle not found' } } },
  { name: 'no token', vehicleId: CONTRACT_VEHICLE_ID, caller: 'nobody', expect: { status: 401 } },
  { name: 'a forged token', vehicleId: CONTRACT_VEHICLE_ID, caller: 'forged', expect: { status: 401 } },
];
