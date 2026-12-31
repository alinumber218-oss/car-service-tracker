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
  let pool: typeof import('./db/pool').pool;

  beforeAll(async () => {
    db = await createTestDatabase('ct_auth', path.join(__dirname, '..', 'db/changelog'));

    // The pool reads DATABASE_URL when ./db/pool is first loaded, so load the app only now.
    process.env.DATABASE_URL = db.url;
    process.env.JWT_ACCESS_SECRET = 'test-access-secret';
    process.env.JWT_REFRESH_SECRET = 'test-refresh-secret';
    pool = (await import('./db/pool')).pool;
    app = (await import('./app')).createApp();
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

  it('answers 400 for malformed JSON', async () => {
    const res = await request(app).post('/auth/login').set('Content-Type', 'application/json').send('{"x"');
    expect(res.status).toBe(400);
  });
});
