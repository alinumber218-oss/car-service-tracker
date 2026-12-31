/**
 * Consumer side of the ownership contract: the client is run against a stub vehicle-service that answers
 * exactly as VEHICLE_OWNERSHIP_CONTRACT says (the provider side verifies the real service gives those answers).
 */
import {
  OwnershipCaller,
  VEHICLE_OWNERSHIP_CONTRACT,
  vehicleOwnershipPath,
} from '@car-tracker/shared-types';
import http from 'http';
import { AddressInfo } from 'net';
import { OwnershipResult, checkVehicleOwnership } from './vehicleClient';

const headers: Record<OwnershipCaller, string> = {
  alice: 'Bearer token-of-alice',
  bob: 'Bearer token-of-bob',
  nobody: '',
  forged: 'Bearer forged',
};
const callerOf = (authorization: string | undefined): OwnershipCaller | undefined =>
  (Object.keys(headers) as OwnershipCaller[]).find((c) => headers[c] === (authorization ?? ''));

let server: http.Server;
let baseUrl: string;
let mode: 'contract' | 'down' | 'broken-body' | 'redirect' | 'slow' = 'contract';

beforeAll(async () => {
  server = http.createServer((req, res) => {
    if (mode === 'down') { res.writeHead(503).end(); return; }
    if (mode === 'broken-body') { res.writeHead(200, { 'Content-Type': 'application/json' }).end('{"owned":"yes"}'); return; }
    if (mode === 'redirect') { res.writeHead(302, { Location: '/elsewhere' }).end(); return; }
    if (mode === 'slow') return; // never answers
    const caller = callerOf(req.headers.authorization);
    const hit = VEHICLE_OWNERSHIP_CONTRACT.find((c) => vehicleOwnershipPath(c.vehicleId) === req.url && c.caller === caller);
    if (!hit) { res.writeHead(500).end(); return; }
    res.writeHead(hit.expect.status, { 'Content-Type': 'application/json' });
    res.end(hit.expect.body === undefined ? '{}' : JSON.stringify(hit.expect.body));
  });
  await new Promise<void>((resolve) => server.listen(0, '127.0.0.1', resolve));
  baseUrl = `http://127.0.0.1:${(server.address() as AddressInfo).port}`;
  jest.spyOn(console, 'error').mockImplementation(() => undefined);
});
afterAll(() => {
  server.closeAllConnections();
  return new Promise<void>((resolve) => server.close(() => resolve()));
});
beforeEach(() => { mode = 'contract'; });

const expectedFor = (status: number): OwnershipResult =>
  status === 200 ? 'owned' : status === 404 ? 'not-found' : 'unauthorized';

describe('checkVehicleOwnership against the contract', () => {
  it.each(VEHICLE_OWNERSHIP_CONTRACT)('$name -> $expect.status', async (c) => {
    // The stub only knows the contract's vehicle ids; "not-a-uuid" never leaves the service in real life
    // (the route validates the id first), so it is checked on the provider side only.
    if (c.vehicleId === 'not-a-uuid') return;
    const result = await checkVehicleOwnership(c.vehicleId, headers[c.caller], { baseUrl });
    expect(result).toBe(expectedFor(c.expect.status));
  });
});

describe('checkVehicleOwnership when vehicle-service misbehaves', () => {
  const id = VEHICLE_OWNERSHIP_CONTRACT[0].vehicleId;

  it('answers unavailable on a 5xx', async () => {
    mode = 'down';
    expect(await checkVehicleOwnership(id, headers.alice, { baseUrl })).toBe('unavailable');
  });

  it('answers unavailable when a 200 does not say owned: true', async () => {
    mode = 'broken-body';
    expect(await checkVehicleOwnership(id, headers.alice, { baseUrl })).toBe('unavailable');
  });

  it('does not follow redirects', async () => {
    mode = 'redirect';
    expect(await checkVehicleOwnership(id, headers.alice, { baseUrl })).toBe('unavailable');
  });

  it('gives up after the timeout', async () => {
    mode = 'slow';
    expect(await checkVehicleOwnership(id, headers.alice, { baseUrl, timeoutMs: 200 })).toBe('unavailable');
  });

  it('answers unavailable when nothing listens', async () => {
    expect(await checkVehicleOwnership(id, headers.alice, { baseUrl: 'http://127.0.0.1:1' })).toBe('unavailable');
  });

  it('answers unavailable when no address is configured', async () => {
    const saved = process.env.VEHICLE_SERVICE_URL;
    delete process.env.VEHICLE_SERVICE_URL;
    try {
      expect(await checkVehicleOwnership(id, headers.alice)).toBe('unavailable');
    } finally {
      if (saved !== undefined) process.env.VEHICLE_SERVICE_URL = saved;
    }
  });
});
