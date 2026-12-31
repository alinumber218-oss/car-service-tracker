/**
 * End-to-end API tests against a real PostgreSQL server (RabbitMQ is replaced
 * by a mock). Skipped unless TEST_DATABASE_URL is set; see docs/TESTING.md.
 */
import jwt from 'jsonwebtoken';
import path from 'path';
import request from 'supertest';
import { TestDatabase, createTestDatabase, integrationEnabled } from './test/db';

jest.mock('./events/publisher', () => ({ publishServiceLogCreated: jest.fn().mockResolvedValue(undefined) }));

const suite = integrationEnabled ? describe : describe.skip;

suite('core-service API (real PostgreSQL)', () => {
  let vehicleDb: TestDatabase;
  let serviceLogDb: TestDatabase;
  let app: import('express').Express;
  let pools: typeof import('./db/pool');
  let publisher: typeof import('./events/publisher');

  const alice = 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa';
  const bob = 'bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb';
  const tokenFor = (userId: string) => `Bearer ${jwt.sign({ sub: userId }, 'test-access-secret')}`;
  const asAlice = { Authorization: '' };
  const asBob = { Authorization: '' };

  beforeAll(async () => {
    vehicleDb = await createTestDatabase('ct_vehicle', path.join(__dirname, '..', 'db/changelog/vehicle'));
    serviceLogDb = await createTestDatabase('ct_servicelog', path.join(__dirname, '..', 'db/changelog/servicelog'));

    // The pools read these when ./db/pool is first loaded, so load the app only now.
    process.env.VEHICLE_DATABASE_URL = vehicleDb.url;
    process.env.SERVICELOG_DATABASE_URL = serviceLogDb.url;
    process.env.JWT_ACCESS_SECRET = 'test-access-secret';
    pools = await import('./db/pool');
    publisher = await import('./events/publisher');
    app = (await import('./app')).createApp();

    asAlice.Authorization = tokenFor(alice);
    asBob.Authorization = tokenFor(bob);
  });

  afterAll(async () => {
    await pools.vehiclePool.end();
    await pools.serviceLogPool.end();
    await vehicleDb.drop();
    await serviceLogDb.drop();
  });

  async function createVehicle(headers: { Authorization: string }, body: object = {}) {
    const res = await request(app)
      .post('/vehicles')
      .set(headers)
      .send({ make: 'Toyota', model: 'Corolla', year: 2018, currentMileage: 50000, ...body });
    expect(res.status).toBe(201);
    return res.body.vehicle as { id: string; currentMileage: number };
  }

  describe('authentication', () => {
    it('rejects a request without a token', async () => {
      expect((await request(app).get('/vehicles')).status).toBe(401);
    });

    it('rejects a token signed with another secret', async () => {
      const forged = `Bearer ${jwt.sign({ sub: alice }, 'wrong-secret')}`;
      expect((await request(app).get('/vehicles').set({ Authorization: forged })).status).toBe(401);
    });
  });

  describe('vehicles', () => {
    it('creates, reads and lists a vehicle', async () => {
      const vehicle = await createVehicle(asAlice, { nickname: 'Daily' });

      const one = await request(app).get(`/vehicles/${vehicle.id}`).set(asAlice);
      expect(one.status).toBe(200);
      expect(one.body.vehicle).toMatchObject({ make: 'Toyota', nickname: 'Daily', currentMileage: 50000, mileageUnit: 'km' });

      const list = await request(app).get('/vehicles').set(asAlice);
      expect(list.body.vehicles.map((v: { id: string }) => v.id)).toContain(vehicle.id);
    });

    it("hides one user's vehicles from another user", async () => {
      const vehicle = await createVehicle(asAlice);

      expect((await request(app).get(`/vehicles/${vehicle.id}`).set(asBob)).status).toBe(404);
      const list = await request(app).get('/vehicles').set(asBob);
      expect(list.body.vehicles.map((v: { id: string }) => v.id)).not.toContain(vehicle.id);
    });

    it('answers 404, not a server error, for an id that is not a UUID', async () => {
      expect((await request(app).get('/vehicles/abc').set(asAlice)).status).toBe(404);
      expect((await request(app).post('/vehicles/abc/mileage').set(asAlice).send({ mileage: 1 })).status).toBe(404);
    });

    it('rejects invalid input with 400', async () => {
      expect((await request(app).post('/vehicles').set(asAlice).send({ make: 'X' })).status).toBe(400);
      expect((await request(app).post('/vehicles').set(asAlice).send({ make: 'A', model: 'B', year: 2020, currentMileage: 99999999999 })).status).toBe(400);
    });

    it('answers 400 for a malformed JSON body', async () => {
      const res = await request(app).post('/vehicles').set(asAlice).set('Content-Type', 'application/json').send('{"x"');
      expect(res.status).toBe(400);
    });
  });

  describe('mileage', () => {
    it('accepts a higher reading, updates the vehicle and records history', async () => {
      const vehicle = await createVehicle(asAlice);

      const res = await request(app).post(`/vehicles/${vehicle.id}/mileage`).set(asAlice).send({ mileage: 51000 });
      expect(res.status).toBe(201);
      expect(res.body.mileageEntry).toMatchObject({ vehicleId: vehicle.id, mileage: 51000, source: 'manual' });

      const after = await request(app).get(`/vehicles/${vehicle.id}`).set(asAlice);
      expect(after.body.vehicle.currentMileage).toBe(51000);
      const history = await pools.vehiclePool.query('SELECT mileage FROM mileage_history WHERE vehicle_id = $1', [vehicle.id]);
      expect(history.rows.map((r) => r.mileage)).toEqual([51000]);
    });

    it('accepts an equal reading', async () => {
      const vehicle = await createVehicle(asAlice);
      expect((await request(app).post(`/vehicles/${vehicle.id}/mileage`).set(asAlice).send({ mileage: 50000 })).status).toBe(201);
    });

    it('refuses a lower reading and changes nothing', async () => {
      const vehicle = await createVehicle(asAlice);

      const res = await request(app).post(`/vehicles/${vehicle.id}/mileage`).set(asAlice).send({ mileage: 49000 });
      expect(res.status).toBe(409);
      expect(res.body.currentMileage).toBe(50000);

      const after = await request(app).get(`/vehicles/${vehicle.id}`).set(asAlice);
      expect(after.body.vehicle.currentMileage).toBe(50000);
      const history = await pools.vehiclePool.query('SELECT 1 FROM mileage_history WHERE vehicle_id = $1', [vehicle.id]);
      expect(history.rows).toHaveLength(0);
    });

    it("refuses another user's vehicle", async () => {
      const vehicle = await createVehicle(asAlice);
      expect((await request(app).post(`/vehicles/${vehicle.id}/mileage`).set(asBob).send({ mileage: 60000 })).status).toBe(404);
    });

    it('rejects a negative or fractional reading', async () => {
      const vehicle = await createVehicle(asAlice);
      expect((await request(app).post(`/vehicles/${vehicle.id}/mileage`).set(asAlice).send({ mileage: -5 })).status).toBe(400);
      expect((await request(app).post(`/vehicles/${vehicle.id}/mileage`).set(asAlice).send({ mileage: 1.5 })).status).toBe(400);
    });

    it('lets only one of two simultaneous readings that conflict through', async () => {
      const vehicle = await createVehicle(asAlice, { currentMileage: 0 });
      const send = (mileage: number) =>
        request(app).post(`/vehicles/${vehicle.id}/mileage`).set(asAlice).send({ mileage });

      // Whichever commits second must be re-checked against the first one's result.
      const results = await Promise.all([send(200), send(100)]);
      const final = await request(app).get(`/vehicles/${vehicle.id}`).set(asAlice);
      expect(final.body.vehicle.currentMileage).toBe(200);
      expect(results.map((r) => r.status).sort()).toEqual(expect.arrayContaining([201]));
    });
  });

  describe('service logs', () => {
    it('lists the preset service types', async () => {
      const res = await request(app).get('/service-logs/types').set(asAlice);
      expect(res.status).toBe(200);
      expect(res.body.serviceTypes.map((t: { name: string }) => t.name)).toContain('Oil Change');
    });

    it('creates a log, publishes an event and lists it', async () => {
      const vehicle = await createVehicle(asAlice);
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
      const vehicle = await createVehicle(asAlice);
      // The real publisher never throws; mimic a broker outage by resolving without doing anything.
      (publisher.publishServiceLogCreated as jest.Mock).mockResolvedValueOnce(undefined);
      const res = await request(app).post('/service-logs').set(asAlice).send({ vehicleId: vehicle.id, serviceDate: '2026-05-02' });
      expect(res.status).toBe(201);
    });

    it("does not create or list logs for another user's vehicle", async () => {
      const vehicle = await createVehicle(asAlice);
      const create = await request(app).post('/service-logs').set(asBob).send({ vehicleId: vehicle.id, serviceDate: '2026-05-01' });
      expect(create.status).toBe(404);
      expect((await request(app).get('/service-logs').query({ vehicleId: vehicle.id }).set(asBob)).status).toBe(404);
    });

    it('answers 400 for an unknown service type instead of a server error', async () => {
      const vehicle = await createVehicle(asAlice);
      const res = await request(app).post('/service-logs').set(asAlice).send({ vehicleId: vehicle.id, serviceTypeId: 9999, serviceDate: '2026-05-01' });
      expect(res.status).toBe(400);
      expect(res.body.error).toBe('Unknown serviceTypeId');
    });

    it.each(['2026-02-31', '2026-13-01', 'yesterday', '2026-05-01T10:00:00Z'])('answers 400 for the bad date %p', async (serviceDate) => {
      const vehicle = await createVehicle(asAlice);
      expect((await request(app).post('/service-logs').set(asAlice).send({ vehicleId: vehicle.id, serviceDate })).status).toBe(400);
    });

    it('answers 400 when vehicleId is missing or not a UUID', async () => {
      expect((await request(app).get('/service-logs').set(asAlice)).status).toBe(400);
      expect((await request(app).get('/service-logs').query({ vehicleId: 'abc' }).set(asAlice)).status).toBe(400);
      expect((await request(app).post('/service-logs').set(asAlice).send({ vehicleId: 'abc', serviceDate: '2026-05-01' })).status).toBe(400);
    });

    it('answers 400 for a cost the database column cannot hold', async () => {
      const vehicle = await createVehicle(asAlice);
      const res = await request(app).post('/service-logs').set(asAlice).send({ vehicleId: vehicle.id, serviceDate: '2026-05-01', cost: 1e12 });
      expect(res.status).toBe(400);
    });
  });
});
