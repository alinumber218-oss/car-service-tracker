/**
 * End-to-end API tests against a real PostgreSQL server.
 * Skipped unless TEST_DATABASE_URL is set; see docs/TESTING.md.
 */
import jwt from 'jsonwebtoken';
import path from 'path';
import request from 'supertest';
import { TestDatabase, createTestDatabase, integrationEnabled } from './test/db';

const suite = integrationEnabled ? describe : describe.skip;

suite('auth-service API (real PostgreSQL)', () => {
  let db: TestDatabase;
  let app: import('express').Express;
  let createApp: typeof import('./app').createApp;
  // The tests register dozens of users from one address; the limits get their own tests below.
  const relaxed = { windowMs: 60_000, authPerIp: 10_000, loginFailuresPerEmail: 10_000, refreshPerIp: 10_000, smsPerIp: 10_000, smsPerPhone: 10_000 };
  let pool: typeof import('./db/pool').pool;

  beforeAll(async () => {
    db = await createTestDatabase('ct_auth', path.join(__dirname, '..', 'db/changelog'));

    // The pool reads DATABASE_URL when ./db/pool is first loaded, so load the app only now.
    process.env.DATABASE_URL = db.url;
    process.env.JWT_ACCESS_SECRET = 'test-access-secret';
    process.env.JWT_REFRESH_SECRET = 'test-refresh-secret';
    pool = (await import('./db/pool')).pool;
    createApp = (await import('./app')).createApp;
    app = createApp({ rateLimits: relaxed });
  });

  afterAll(async () => {
    await pool.end();
    await db.drop();
  });

  const credentials = (email: string) => ({ email, password: 'correct horse battery', displayName: 'Test User' });

  async function register(email: string) {
    const res = await request(app).post('/auth/register').send(credentials(email));
    expect(res.status).toBe(201);
    return res.body as { user: { id: string }; tokens: { accessToken: string; refreshToken: string } };
  }

  describe('register', () => {
    it('creates an account and returns tokens, without leaking the password hash', async () => {
      const body = await register('new@example.com');
      expect(body.user).toMatchObject({ email: 'new@example.com', displayName: 'Test User', authProvider: 'password' });
      expect(Object.keys(body.user)).not.toEqual(expect.arrayContaining(['passwordHash']));
      expect(JSON.stringify(body)).not.toMatch(/password_?hash|\$2[aby]\$/i);
      expect(body.tokens.accessToken).toBeTruthy();
    });

    it('stores a bcrypt hash, never the password', async () => {
      await register('hash@example.com');
      const row = await pool.query('SELECT password_hash FROM users WHERE email = $1', ['hash@example.com']);
      expect(row.rows[0].password_hash).toMatch(/^\$2[aby]\$/);
      expect(row.rows[0].password_hash).not.toContain('correct horse');
    });

    it('stores only a hash of the refresh token', async () => {
      const { user, tokens } = await register('rt@example.com');
      const rows = await pool.query('SELECT token_hash FROM refresh_tokens WHERE user_id = $1', [user.id]);
      expect(rows.rows).toHaveLength(1);
      expect(rows.rows[0].token_hash).not.toBe(tokens.refreshToken);
    });

    it('refuses a duplicate email with 409', async () => {
      await register('dup@example.com');
      const again = await request(app).post('/auth/register').send(credentials('dup@example.com'));
      expect(again.status).toBe(409);
    });

    it('answers 409, not a server error, when two registrations race', async () => {
      const results = await Promise.all([
        request(app).post('/auth/register').send(credentials('race@example.com')),
        request(app).post('/auth/register').send(credentials('race@example.com')),
      ]);
      expect(results.map((r) => r.status).sort()).toEqual([201, 409]);
    });

    it.each([
      [{ email: 'not-an-email', password: 'long enough pw' }],
      [{ email: 'a@example.com', password: 'short' }],
      [{ password: 'long enough pw' }],
      [{}],
    ])('rejects invalid input %j with 400', async (body) => {
      expect((await request(app).post('/auth/register').send(body)).status).toBe(400);
    });
  });

  describe('login', () => {
    it('logs in with the right password', async () => {
      await register('login@example.com');
      const res = await request(app).post('/auth/login').send({ email: 'login@example.com', password: 'correct horse battery' });
      expect(res.status).toBe(200);
      expect(res.body.tokens.accessToken).toBeTruthy();
    });

    it('gives the same 401 for a wrong password and an unknown email', async () => {
      await register('who@example.com');
      const wrong = await request(app).post('/auth/login').send({ email: 'who@example.com', password: 'nope nope nope' });
      const unknown = await request(app).post('/auth/login').send({ email: 'nobody@example.com', password: 'nope nope nope' });
      expect(wrong.status).toBe(401);
      expect(unknown.status).toBe(401);
      expect(wrong.body).toEqual(unknown.body);
    });
  });

  describe('refresh and me', () => {
    it('issues a new access token from a valid refresh token', async () => {
      const { tokens, user } = await register('refresh@example.com');
      const res = await request(app).post('/auth/refresh').send({ refreshToken: tokens.refreshToken });
      expect(res.status).toBe(200);
      const payload = jwt.verify(res.body.accessToken, 'test-access-secret') as { sub: string };
      expect(payload.sub).toBe(user.id);
    });

    it('refuses garbage, and an access token used as a refresh token', async () => {
      const { tokens } = await register('garbage@example.com');
      expect((await request(app).post('/auth/refresh').send({ refreshToken: 'garbage' })).status).toBe(401);
      expect((await request(app).post('/auth/refresh').send({ refreshToken: tokens.accessToken })).status).toBe(401);
    });

    it('refuses a refresh token that was revoked', async () => {
      const { tokens, user } = await register('revoked@example.com');
      await pool.query('UPDATE refresh_tokens SET revoked_at = now() WHERE user_id = $1', [user.id]);
      expect((await request(app).post('/auth/refresh').send({ refreshToken: tokens.refreshToken })).status).toBe(401);
    });

    it('returns the current user for a valid access token', async () => {
      const { tokens, user } = await register('me@example.com');
      const res = await request(app).get('/auth/me').set('Authorization', `Bearer ${tokens.accessToken}`);
      expect(res.status).toBe(200);
      expect(res.body.user.id).toBe(user.id);
    });

    it('refuses /me without a token or with a refresh token', async () => {
      const { tokens } = await register('me2@example.com');
      expect((await request(app).get('/auth/me')).status).toBe(401);
      expect((await request(app).get('/auth/me').set('Authorization', `Bearer ${tokens.refreshToken}`)).status).toBe(401);
    });
  });

  describe('refresh token rotation', () => {
    const refresh = (refreshToken: string) => request(app).post('/auth/refresh').send({ refreshToken });

    it('hands out a new refresh token and retires the old one', async () => {
      const { tokens } = await register('rotate@example.com');
      const first = await refresh(tokens.refreshToken);
      expect(first.status).toBe(200);
      expect(first.body.refreshToken).toBeTruthy();
      expect(first.body.refreshToken).not.toBe(tokens.refreshToken);

      expect((await refresh(tokens.refreshToken)).status).toBe(401);
      const second = await refresh(first.body.refreshToken);
      expect(second.status).toBe(200);
      expect(second.body.refreshToken).not.toBe(first.body.refreshToken);
    });

    it('stores only hashes and keeps one live token per session', async () => {
      const { tokens, user } = await register('rotate2@example.com');
      await refresh(tokens.refreshToken);
      const rows = await pool.query('SELECT revoked_at FROM refresh_tokens WHERE user_id = $1 ORDER BY created_at', [user.id]);
      expect(rows.rows.map((r) => r.revoked_at !== null)).toEqual([true, false]);
    });

    it('lets only one of two simultaneous refreshes win, without ending the session', async () => {
      const { tokens } = await register('twice@example.com');
      const [a, b] = await Promise.all([refresh(tokens.refreshToken), refresh(tokens.refreshToken)]);
      expect([a.status, b.status].sort()).toEqual([200, 401]);
      const winner = a.status === 200 ? a : b;
      expect((await refresh(winner.body.refreshToken)).status).toBe(200);
    });

    it('ends every session when an old token is replayed after the grace period', async () => {
      const { tokens, user } = await register('stolen@example.com');
      const rotated = await refresh(tokens.refreshToken);
      await pool.query(`UPDATE refresh_tokens SET revoked_at = now() - interval '5 minutes' WHERE user_id = $1 AND revoked_at IS NOT NULL`, [user.id]);

      expect((await refresh(tokens.refreshToken)).status).toBe(401);
      // the thief's replay also killed the legitimate new token
      expect((await refresh(rotated.body.refreshToken)).status).toBe(401);
    });

    it('does not end the session for a replay right after a rotation (a retry)', async () => {
      const { tokens } = await register('retry@example.com');
      const rotated = await refresh(tokens.refreshToken);
      expect((await refresh(tokens.refreshToken)).status).toBe(401);
      expect((await refresh(rotated.body.refreshToken)).status).toBe(200);
    });

    it('refuses an expired refresh token', async () => {
      const { tokens, user } = await register('expired@example.com');
      await pool.query(`UPDATE refresh_tokens SET expires_at = now() - interval '1 minute' WHERE user_id = $1`, [user.id]);
      expect((await refresh(tokens.refreshToken)).status).toBe(401);
    });
  });

  describe('logout', () => {
    it('revokes the refresh token it is given', async () => {
      const { tokens } = await register('bye@example.com');
      expect((await request(app).post('/auth/logout').send({ refreshToken: tokens.refreshToken })).status).toBe(204);
      expect((await request(app).post('/auth/refresh').send({ refreshToken: tokens.refreshToken })).status).toBe(401);
    });

    it('answers 204 for a token it does not know, and 400 for no token', async () => {
      expect((await request(app).post('/auth/logout').send({ refreshToken: 'whatever' })).status).toBe(204);
      expect((await request(app).post('/auth/logout').send({})).status).toBe(400);
    });

    it('logout-all ends every session of the user, and only theirs', async () => {
      const { tokens } = await register('all@example.com');
      const other = await register('all-other@example.com');
      const second = await request(app).post('/auth/login').send({ email: 'all@example.com', password: 'correct horse battery' });
      expect((await request(app).post('/auth/logout-all')).status).toBe(401);

      const res = await request(app).post('/auth/logout-all').set('Authorization', `Bearer ${tokens.accessToken}`);
      expect(res.status).toBe(204);
      for (const token of [tokens.refreshToken, second.body.tokens.refreshToken]) {
        expect((await request(app).post('/auth/refresh').send({ refreshToken: token })).status).toBe(401);
      }
      expect((await request(app).post('/auth/refresh').send({ refreshToken: other.tokens.refreshToken })).status).toBe(200);
    });
  });

  describe('rate limiting', () => {
    it('blocks an e-mail address after repeated failed logins, even with the right password', async () => {
      const limited = createApp({ rateLimits: { ...relaxed, loginFailuresPerEmail: 3 } });
      await register('guess@example.com');
      for (let i = 0; i < 3; i++) {
        expect((await request(limited).post('/auth/login').send({ email: 'guess@example.com', password: 'wrong wrong wrong' })).status).toBe(401);
      }
      const blocked = await request(limited).post('/auth/login').send({ email: 'GUESS@example.com', password: 'correct horse battery' });
      expect(blocked.status).toBe(429);
      expect(blocked.body.error).toMatch(/Too many attempts/);
      expect(blocked.headers['retry-after']).toBeTruthy();

      // another address is not affected
      await register('guess2@example.com');
      expect((await request(limited).post('/auth/login').send({ email: 'guess2@example.com', password: 'correct horse battery' })).status).toBe(200);
    });

    it('does not count successful logins against an address', async () => {
      const limited = createApp({ rateLimits: { ...relaxed, loginFailuresPerEmail: 2 } });
      await register('fine@example.com');
      for (let i = 0; i < 5; i++) {
        expect((await request(limited).post('/auth/login').send({ email: 'fine@example.com', password: 'correct horse battery' })).status).toBe(200);
      }
    });

    it('limits register and login requests per client address', async () => {
      const limited = createApp({ rateLimits: { ...relaxed, authPerIp: 2 } });
      expect((await request(limited).post('/auth/register').send(credentials('ip1@example.com'))).status).toBe(201);
      expect((await request(limited).post('/auth/register').send(credentials('ip2@example.com'))).status).toBe(201);
      expect((await request(limited).post('/auth/register').send(credentials('ip3@example.com'))).status).toBe(429);
    });

    it('limits refresh requests per client address', async () => {
      const limited = createApp({ rateLimits: { ...relaxed, refreshPerIp: 2 } });
      for (let i = 0; i < 2; i++) await request(limited).post('/auth/refresh').send({ refreshToken: 'x' });
      expect((await request(limited).post('/auth/refresh').send({ refreshToken: 'x' })).status).toBe(429);
    });

    it('tells apart clients behind the gateway by X-Forwarded-For', async () => {
      const limited = createApp({ rateLimits: { ...relaxed, authPerIp: 1 } });
      const post = (ip: string, email: string) =>
        request(limited).post('/auth/register').set('X-Forwarded-For', ip).send(credentials(email));
      expect((await post('203.0.113.1', 'xff1@example.com')).status).toBe(201);
      expect((await post('203.0.113.1', 'xff2@example.com')).status).toBe(429);
      expect((await post('203.0.113.2', 'xff3@example.com')).status).toBe(201);
    });
  });

  it('answers 400 for malformed JSON', async () => {
    const res = await request(app).post('/auth/login').set('Content-Type', 'application/json').send('{"x"');
    expect(res.status).toBe(400);
  });
});
