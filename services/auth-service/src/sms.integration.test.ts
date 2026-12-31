/** SMS login against a real PostgreSQL server. Skipped unless TEST_DATABASE_URL is set. */
import path from 'path';
import request from 'supertest';
import { FakeSmsProvider } from './sms';
import { SmsProvider } from './sms/types';
import { TestDatabase, createTestDatabase, integrationEnabled } from './test/db';

const suite = integrationEnabled ? describe : describe.skip;

suite('SMS login (real PostgreSQL)', () => {
  let db: TestDatabase;
  let pool: typeof import('./db/pool').pool;
  let createApp: typeof import('./app').createApp;
  let fake: FakeSmsProvider;
  let app: import('express').Express;
  const relaxed = { windowMs: 60_000, authPerIp: 10_000, loginFailuresPerEmail: 10_000, refreshPerIp: 10_000, smsPerIp: 10_000, smsPerPhone: 10_000 };
  let n = 0;

  beforeAll(async () => {
    db = await createTestDatabase('ct_auth_sms', path.join(__dirname, '..', 'db/changelog'));
    process.env.DATABASE_URL = db.url;
    process.env.JWT_ACCESS_SECRET = 'test-access-secret';
    process.env.JWT_REFRESH_SECRET = 'test-refresh-secret';
    jest.spyOn(console, 'log').mockImplementation(() => undefined);
    pool = (await import('./db/pool')).pool;
    createApp = (await import('./app')).createApp;
    fake = new FakeSmsProvider();
    app = createApp({ rateLimits: relaxed, smsProvider: fake });
  });
  afterAll(async () => {
    await pool.end();
    await db.drop();
  });

  const nextPhone = () => `+4915100${String(100000 + ++n)}`;
  const codeFor = (phone: string) => /(\d{6})/.exec(fake.lastTo(phone)?.text ?? '')?.[1] as string;
  const clearCooldown = (phone: string) => pool.query('UPDATE sms_codes SET created_at = created_at - interval \'2 minutes\' WHERE phone = $1', [phone]);

  async function register() {
    const email = `u${++n}@example.com`;
    const res = await request(app).post('/auth/register').send({ email, password: 'correct horse battery' });
    expect(res.status).toBe(201);
    return { email, token: res.body.tokens.accessToken as string, id: res.body.user.id as string };
  }
  async function linkedUser(phone = nextPhone()) {
    const u = await register();
    expect((await request(app).post('/auth/phone').set('Authorization', `Bearer ${u.token}`).send({ phone })).status).toBe(202);
    const res = await request(app).post('/auth/phone/verify').set('Authorization', `Bearer ${u.token}`).send({ phone, code: codeFor(phone) });
    expect(res.status).toBe(200);
    return { ...u, phone };
  }

  it('is absent when no provider is configured', async () => {
    const off = createApp({ rateLimits: relaxed });
    expect((await request(off).post('/auth/sms/request').send({ phone: '+4915112345678' })).status).toBe(404);
  });

  describe('linking a number', () => {
    it('needs a signed-in user and a valid number', async () => {
      expect((await request(app).post('/auth/phone').send({ phone: nextPhone() })).status).toBe(401);
      const u = await register();
      const res = await request(app).post('/auth/phone').set('Authorization', `Bearer ${u.token}`).send({ phone: '0151 123' });
      expect(res.status).toBe(400);
    });

    it('stores the number only after the right code, and shows just its last four digits', async () => {
      const u = await register();
      const phone = nextPhone();
      await request(app).post('/auth/phone').set('Authorization', `Bearer ${u.token}`).send({ phone });
      expect((await pool.query('SELECT phone FROM users WHERE id = $1', [u.id])).rows[0].phone).toBeNull();
      const res = await request(app).post('/auth/phone/verify').set('Authorization', `Bearer ${u.token}`).send({ phone, code: codeFor(phone) });
      expect(res.status).toBe(200);
      expect(res.body.user.phoneLast4).toBe(phone.slice(-4));
      expect(JSON.stringify(res.body)).not.toContain(phone);
      const me = await request(app).get('/auth/me').set('Authorization', `Bearer ${u.token}`);
      expect(me.body.user.id).toBe(u.id);
    });

    it('rejects a wrong code and a code requested by someone else', async () => {
      const a = await register();
      const b = await register();
      const phone = nextPhone();
      await request(app).post('/auth/phone').set('Authorization', `Bearer ${a.token}`).send({ phone });
      const code = codeFor(phone);
      expect((await request(app).post('/auth/phone/verify').set('Authorization', `Bearer ${a.token}`).send({ phone, code: code === '000000' ? '000001' : '000000' })).status).toBe(401);
      expect((await request(app).post('/auth/phone/verify').set('Authorization', `Bearer ${b.token}`).send({ phone, code })).status).toBe(401);
    });

    it('sends no code for a number that belongs to another account, and answers the same', async () => {
      const owner = await linkedUser();
      const other = await register();
      fake.outbox.length = 0;
      const res = await request(app).post('/auth/phone').set('Authorization', `Bearer ${other.token}`).send({ phone: owner.phone });
      expect(res.status).toBe(202);
      expect(fake.outbox).toHaveLength(0);
    });

    it('removes the number again', async () => {
      const u = await linkedUser();
      expect((await request(app).delete('/auth/phone').set('Authorization', `Bearer ${u.token}`)).status).toBe(204);
      expect((await pool.query('SELECT phone FROM users WHERE id = $1', [u.id])).rows[0].phone).toBeNull();
    });

    it('does not remove the number from an account that has no password', async () => {
      const u = await linkedUser();
      await pool.query('UPDATE users SET password_hash = NULL WHERE id = $1', [u.id]);
      expect((await request(app).delete('/auth/phone').set('Authorization', `Bearer ${u.token}`)).status).toBe(409);
    });
  });

  describe('signing in with a code', () => {
    it('returns the same shape as the password login, and the refresh token works', async () => {
      const u = await linkedUser();
      expect((await request(app).post('/auth/sms/request').send({ phone: u.phone })).status).toBe(202);
      const res = await request(app).post('/auth/sms/verify').send({ phone: u.phone, code: codeFor(u.phone) });
      expect(res.status).toBe(200);
      expect(res.body.user.id).toBe(u.id);
      expect(res.body.tokens).toEqual({ accessToken: expect.any(String), refreshToken: expect.any(String), expiresIn: 900 });
      const refreshed = await request(app).post('/auth/refresh').send({ refreshToken: res.body.tokens.refreshToken });
      expect(refreshed.status).toBe(200);
    });

    it('accepts the number with spaces', async () => {
      const u = await linkedUser();
      const spaced = `${u.phone.slice(0, 3)} ${u.phone.slice(3, 6)} ${u.phone.slice(6)}`;
      await request(app).post('/auth/sms/request').send({ phone: spaced });
      const res = await request(app).post('/auth/sms/verify').send({ phone: spaced, code: codeFor(u.phone) });
      expect(res.status).toBe(200);
    });

    it('works once only', async () => {
      const u = await linkedUser();
      await request(app).post('/auth/sms/request').send({ phone: u.phone });
      const code = codeFor(u.phone);
      expect((await request(app).post('/auth/sms/verify').send({ phone: u.phone, code })).status).toBe(200);
      expect((await request(app).post('/auth/sms/verify').send({ phone: u.phone, code })).status).toBe(401);
    });

    it('answers a request for an unknown number exactly like a known one, and sends nothing', async () => {
      const known = await linkedUser();
      const a = await request(app).post('/auth/sms/request').send({ phone: known.phone });
      fake.outbox.length = 0;
      const b = await request(app).post('/auth/sms/request').send({ phone: nextPhone() });
      expect(b.status).toBe(a.status);
      expect(b.body).toEqual(a.body);
      expect(fake.outbox).toHaveLength(0);
    });

    it('does not send again within the cooldown, and a new code replaces the old one', async () => {
      const u = await linkedUser();
      await request(app).post('/auth/sms/request').send({ phone: u.phone });
      const first = codeFor(u.phone);
      fake.outbox.length = 0;
      await request(app).post('/auth/sms/request').send({ phone: u.phone });
      expect(fake.outbox).toHaveLength(0);
      await clearCooldown(u.phone);
      await request(app).post('/auth/sms/request').send({ phone: u.phone });
      const second = codeFor(u.phone);
      expect(fake.outbox).toHaveLength(1);
      expect((await pool.query("SELECT 1 FROM sms_codes WHERE phone = $1 AND purpose = 'login'", [u.phone])).rows).toHaveLength(1);
      if (first !== second) expect((await request(app).post('/auth/sms/verify').send({ phone: u.phone, code: first })).status).toBe(401);
    });

    it('rejects an expired code', async () => {
      const u = await linkedUser();
      await request(app).post('/auth/sms/request').send({ phone: u.phone });
      await pool.query("UPDATE sms_codes SET expires_at = now() - interval '1 second' WHERE phone = $1", [u.phone]);
      expect((await request(app).post('/auth/sms/verify').send({ phone: u.phone, code: codeFor(u.phone) })).status).toBe(401);
    });

    it('kills the code after five wrong guesses, even if the sixth is right', async () => {
      const u = await linkedUser();
      await request(app).post('/auth/sms/request').send({ phone: u.phone });
      const right = codeFor(u.phone);
      const wrong = right === '123456' ? '654321' : '123456';
      for (let i = 0; i < 5; i++) expect((await request(app).post('/auth/sms/verify').send({ phone: u.phone, code: wrong })).status).toBe(401);
      expect((await request(app).post('/auth/sms/verify').send({ phone: u.phone, code: right })).status).toBe(401);
    });

    it('lets only one of several parallel correct guesses in', async () => {
      const u = await linkedUser();
      await request(app).post('/auth/sms/request').send({ phone: u.phone });
      const code = codeFor(u.phone);
      const results = await Promise.all(Array.from({ length: 5 }, () => request(app).post('/auth/sms/verify').send({ phone: u.phone, code })));
      expect(results.filter((r) => r.status === 200)).toHaveLength(1);
    });

    it('does not accept a link code as a login code', async () => {
      const u = await register();
      const phone = nextPhone();
      await request(app).post('/auth/phone').set('Authorization', `Bearer ${u.token}`).send({ phone });
      expect((await request(app).post('/auth/sms/verify').send({ phone, code: codeFor(phone) })).status).toBe(401);
    });

    it('rejects malformed input', async () => {
      expect((await request(app).post('/auth/sms/request').send({})).status).toBe(400);
      expect((await request(app).post('/auth/sms/verify').send({ phone: nextPhone(), code: 'abc' })).status).toBe(400);
    });

    it('still answers 202 when the provider fails, and logs no number or code', async () => {
      const u = await linkedUser();
      const errors = jest.spyOn(console, 'error').mockImplementation(() => undefined);
      const broken: SmsProvider = { name: 'broken', send: async () => { throw new Error('the SMS provider answered HTTP 503'); } };
      const failing = createApp({ rateLimits: relaxed, smsProvider: broken });
      await clearCooldown(u.phone);
      expect((await request(failing).post('/auth/sms/request').send({ phone: u.phone })).status).toBe(202);
      const logged = errors.mock.calls.flat().join(' ');
      expect(logged).toContain('broken');
      expect(logged).not.toContain(u.phone);
      errors.mockRestore();
    });
  });

  describe('rate limiting', () => {
    it('limits code requests per number', async () => {
      const limited = createApp({ rateLimits: { ...relaxed, smsPerPhone: 2 }, smsProvider: fake });
      const phone = nextPhone();
      expect((await request(limited).post('/auth/sms/request').send({ phone })).status).toBe(202);
      expect((await request(limited).post('/auth/sms/request').send({ phone })).status).toBe(202);
      expect((await request(limited).post('/auth/sms/request').send({ phone })).status).toBe(429);
      expect((await request(limited).post('/auth/sms/request').send({ phone: nextPhone() })).status).toBe(202);
    });
    it('limits SMS calls per address', async () => {
      const limited = createApp({ rateLimits: { ...relaxed, smsPerIp: 2 }, smsProvider: fake });
      await request(limited).post('/auth/sms/verify').send({ phone: nextPhone(), code: '111111' });
      await request(limited).post('/auth/sms/verify').send({ phone: nextPhone(), code: '111111' });
      expect((await request(limited).post('/auth/sms/verify').send({ phone: nextPhone(), code: '111111' })).status).toBe(429);
    });
  });
});
