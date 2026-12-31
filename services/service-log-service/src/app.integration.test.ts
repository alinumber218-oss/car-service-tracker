/**
 * End-to-end API tests against a real PostgreSQL server. RabbitMQ is replaced by a mock, and vehicle-service
 * by a small stub that knows which vehicle belongs to whom (the real contract is checked in vehicleClient.test.ts
 * and in vehicle-service's own tests). Skipped unless TEST_DATABASE_URL is set; see docs/TESTING.md.
 */
import { randomUUID } from 'crypto';
import http from 'http';
import jwt from 'jsonwebtoken';
import { AddressInfo } from 'net';
import path from 'path';
import request from 'supertest';
import { TestDatabase, createTestDatabase, integrationEnabled } from './test/db';

jest.mock('./events/publisher', () => ({ publishServiceLogCreated: jest.fn().mockResolvedValue(undefined) }));

const suite = integrationEnabled ? describe : describe.skip;

suite('service-log-service API (real PostgreSQL)', () => {
  let serviceLogDb: TestDatabase;
  let app: import('express').Express;
  let pools: typeof import('./db/pool');
  let vehicleStub: http.Server;
  // vehicle id -> owner, and how the stub answers (flipped by the failure tests)
  const owners = new Map<string, string>();
  let stubMode: 'normal' | 'down' | 'rejects-token' = 'normal';
  let publisher: typeof import('./events/publisher');

  const alice = 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa';
  const bob = 'bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb';
  const tokenFor = (userId: string) => `Bearer ${jwt.sign({ sub: userId }, 'test-access-secret')}`;
  const asAlice = { Authorization: '' };
  const asBob = { Authorization: '' };

  beforeAll(async () => {
    serviceLogDb = await createTestDatabase('ct_servicelog', path.join(__dirname, '..', 'db/changelog/servicelog'));

    vehicleStub = http.createServer((req, res) => {
      if (stubMode === 'down') { res.writeHead(503).end(); return; }
      if (stubMode === 'rejects-token') { res.writeHead(401, { 'Content-Type': 'application/json' }).end('{"error":"nope"}'); return; }
      const match = /^\/vehicles\/([^/]+)\/ownership$/.exec(req.url ?? '');
      const token = (req.headers.authorization ?? '').replace('Bearer ', '');
      const user = (jwt.decode(token) as { sub?: string } | null)?.sub;
      if (match && user && owners.get(match[1]) === user) {
        res.writeHead(200, { 'Content-Type': 'application/json' }).end('{"owned":true}');
      } else {
        res.writeHead(404, { 'Content-Type': 'application/json' }).end('{"error":"Vehicle not found"}');
      }
    });
    await new Promise<void>((resolve) => vehicleStub.listen(0, '127.0.0.1', resolve));
    process.env.VEHICLE_SERVICE_URL = `http://127.0.0.1:${(vehicleStub.address() as AddressInfo).port}`;
    process.env.SERVICELOG_DATABASE_URL = serviceLogDb.url;
    process.env.JWT_ACCESS_SECRET = 'test-access-secret';
    // The pool reads its URL when ./db/pool is first loaded, so load the app only now.
    pools = await import('./db/pool');
    publisher = await import('./events/publisher');
    app = (await import('./app')).createApp();

    asAlice.Authorization = tokenFor(alice);
    asBob.Authorization = tokenFor(bob);
  });

  afterAll(async () => {
    await new Promise<void>((resolve) => { vehicleStub.closeAllConnections(); vehicleStub.close(() => resolve()); });
    await pools.serviceLogPool.end();
    await serviceLogDb.drop();
  });

  /** A vehicle that exists in the stub vehicle-service and belongs to the given user. */
  function createVehicle(headers: { Authorization: string }): { id: string } {
    const id = randomUUID();
    owners.set(id, headers === asAlice ? alice : bob);
    return { id };
  }

  describe('authentication', () => {
    it('rejects a request without a token', async () => {
      expect((await request(app).get('/service-logs/types')).status).toBe(401);
    });

    it('rejects a token signed with another secret', async () => {
      const forged = `Bearer ${jwt.sign({ sub: alice }, 'wrong-secret')}`;
      expect((await request(app).get('/service-logs/types').set({ Authorization: forged })).status).toBe(401);
    });

    it('does not serve vehicle routes any more', async () => {
      expect((await request(app).get('/vehicles').set(asAlice)).status).toBe(404);
    });
  });

  describe('service logs', () => {
    it('lists the preset service types', async () => {
      const res = await request(app).get('/service-logs/types').set(asAlice);
      expect(res.status).toBe(200);
      expect(res.body.serviceTypes.map((t: { name: string }) => t.name)).toContain('Oil Change');
    });

    it('creates a log, publishes an event and lists it', async () => {
      const vehicle = createVehicle(asAlice);
      (publisher.publishServiceLogCreated as jest.Mock).mockClear();

      const created = await request(app)
        .post('/service-logs')
        .set(asAlice)
        .send({ vehicleId: vehicle.id, serviceTypeId: 1, serviceDate: '2026-05-01', mileageAtService: 50500, cost: 89.9, shopName: 'Garage' });
      expect(created.status).toBe(201);
      // A DATE column comes back as the plain date, not a timestamp shifted by timezone.
      expect(created.body.serviceLog).toMatchObject({ serviceDate: '2026-05-01', cost: 89.9, currency: 'EUR', serviceTypeId: 1 });
      expect(publisher.publishServiceLogCreated).toHaveBeenCalledWith(
        expect.objectContaining({ eventType: 'service_log.created', vehicleId: vehicle.id, serviceDate: '2026-05-01' }),
      );

      const list = await request(app).get('/service-logs').query({ vehicleId: vehicle.id }).set(asAlice);
      expect(list.status).toBe(200);
      expect(list.body.serviceLogs).toHaveLength(1);
    });

    it('still saves the log when publishing the event fails', async () => {
      const vehicle = createVehicle(asAlice);
      // The real publisher never throws; mimic a broker outage by resolving without doing anything.
      (publisher.publishServiceLogCreated as jest.Mock).mockResolvedValueOnce(undefined);
      const res = await request(app).post('/service-logs').set(asAlice).send({ vehicleId: vehicle.id, serviceDate: '2026-05-02' });
      expect(res.status).toBe(201);
    });

    it("does not create or list logs for another user's vehicle", async () => {
      const vehicle = createVehicle(asAlice);
      const create = await request(app).post('/service-logs').set(asBob).send({ vehicleId: vehicle.id, serviceDate: '2026-05-01' });
      expect(create.status).toBe(404);
      expect((await request(app).get('/service-logs').query({ vehicleId: vehicle.id }).set(asBob)).status).toBe(404);
    });

    it('answers 400 for an unknown service type instead of a server error', async () => {
      const vehicle = createVehicle(asAlice);
      const res = await request(app).post('/service-logs').set(asAlice).send({ vehicleId: vehicle.id, serviceTypeId: 9999, serviceDate: '2026-05-01' });
      expect(res.status).toBe(400);
      expect(res.body.error).toBe('Unknown serviceTypeId');
    });

    it.each(['2026-02-31', '2026-13-01', 'yesterday', '2026-05-01T10:00:00Z'])('answers 400 for the bad date %p', async (serviceDate) => {
      const vehicle = createVehicle(asAlice);
      expect((await request(app).post('/service-logs').set(asAlice).send({ vehicleId: vehicle.id, serviceDate })).status).toBe(400);
    });

    it('answers 400 when vehicleId is missing or not a UUID', async () => {
      expect((await request(app).get('/service-logs').set(asAlice)).status).toBe(400);
      expect((await request(app).get('/service-logs').query({ vehicleId: 'abc' }).set(asAlice)).status).toBe(400);
      expect((await request(app).post('/service-logs').set(asAlice).send({ vehicleId: 'abc', serviceDate: '2026-05-01' })).status).toBe(400);
    });

    it('answers 400 for a cost the database column cannot hold', async () => {
      const vehicle = createVehicle(asAlice);
      const res = await request(app).post('/service-logs').set(asAlice).send({ vehicleId: vehicle.id, serviceDate: '2026-05-01', cost: 1e12 });
      expect(res.status).toBe(400);
    });
  });

  describe('when vehicle-service cannot give an answer', () => {
    afterEach(() => { stubMode = 'normal'; });

    it('answers 503 and saves nothing when vehicle-service is down', async () => {
      const vehicle = createVehicle(asAlice);
      stubMode = 'down';
      jest.spyOn(console, 'error').mockImplementation(() => undefined);
      const res = await request(app).post('/service-logs').set(asAlice).send({ vehicleId: vehicle.id, serviceDate: '2026-06-01' });
      expect(res.status).toBe(503);
      const rows = await pools.serviceLogPool.query('SELECT 1 FROM service_logs WHERE vehicle_id = $1', [vehicle.id]);
      expect(rows.rows).toHaveLength(0);
      expect((await request(app).get('/service-logs').query({ vehicleId: vehicle.id }).set(asAlice)).status).toBe(503);
    });

    it('answers 502 when vehicle-service refuses a token this service accepted', async () => {
      const vehicle = createVehicle(asAlice);
      stubMode = 'rejects-token';
      jest.spyOn(console, 'error').mockImplementation(() => undefined);
      const res = await request(app).post('/service-logs').set(asAlice).send({ vehicleId: vehicle.id, serviceDate: '2026-06-01' });
      expect(res.status).toBe(502);
    });

    it('passes the caller\'s own token on to vehicle-service', async () => {
      // the stub decides ownership from the token it receives: Bob\'s token must not open Alice\'s vehicle
      const vehicle = createVehicle(asAlice);
      expect((await request(app).get('/service-logs').query({ vehicleId: vehicle.id }).set(asBob)).status).toBe(404);
      expect((await request(app).get('/service-logs').query({ vehicleId: vehicle.id }).set(asAlice)).status).toBe(200);
    });
  });
});
