import bcrypt from 'bcryptjs';
import { Router } from 'express';
import jwt from 'jsonwebtoken';
import { z } from 'zod';
import { pool } from '../db/pool';
import { asyncHandler } from '../middleware/asyncHandler';
import { verifyAccessToken, AuthedRequest } from '../middleware/verifyToken';
import { createLimiters, RateLimits, rateLimitsFromEnv } from '../rateLimits';
import {
  accessTokenTtlSeconds,
  hashToken,
  signAccessToken,
  signRefreshToken,
} from '../tokens';


const registerSchema = z.object({
  email: z.string().email(),
  password: z.string().min(8, 'Password must be at least 8 characters'),
  displayName: z.string().max(100).optional(),
});

const loginSchema = z.object({
  email: z.string().email(),
  password: z.string(),
});

const refreshSchema = z.object({
  refreshToken: z.string(),
});

function toPublicUser(row: any) {
  return {
    id: row.id,
    email: row.email,
    displayName: row.display_name,
    authProvider: row.auth_provider,
    emailVerified: row.email_verified,
    createdAt: row.created_at,
  };
}

export function createAuthRouter(limits: RateLimits = rateLimitsFromEnv()) {
  const router = Router();
  const limiters = createLimiters(limits);

  router.post(
    '/register',
    limiters.authPerIp,
    asyncHandler(async (req, res) => {
      const parsed = registerSchema.safeParse(req.body);
      if (!parsed.success) {
        return res.status(400).json({ error: parsed.error.flatten() });
      }
      const { email, password, displayName } = parsed.data;

      const existing = await pool.query('SELECT id FROM users WHERE email = $1', [email]);
      if (existing.rows.length > 0) {
        return res.status(409).json({ error: 'An account with this email already exists' });
      }

      const passwordHash = await bcrypt.hash(password, 12);

      let user;
      try {
        const result = await pool.query(
          `INSERT INTO users (email, password_hash, display_name, auth_provider)
           VALUES ($1, $2, $3, 'password')
           RETURNING id, email, display_name, auth_provider, email_verified, created_at`,
          [email, passwordHash, displayName ?? null],
        );
        user = result.rows[0];
      } catch (err: any) {
        // 23505 = unique violation: someone registered this email between the check above and now.
        if (err?.code === '23505') {
          return res.status(409).json({ error: 'An account with this email already exists' });
        }
        throw err;
      }

      const accessToken = signAccessToken(user.id);
      const refreshToken = signRefreshToken(user.id);

      await pool.query(
        `INSERT INTO refresh_tokens (user_id, token_hash, expires_at)
         VALUES ($1, $2, now() + interval '30 days')`,
        [user.id, hashToken(refreshToken)],
      );

      return res.status(201).json({
        user: toPublicUser(user),
        tokens: { accessToken, refreshToken, expiresIn: accessTokenTtlSeconds() },
      });
    }),
  );

  router.post(
    '/login',
    limiters.authPerIp,
    limiters.loginPerEmail,
    asyncHandler(async (req, res) => {
      const parsed = loginSchema.safeParse(req.body);
      if (!parsed.success) {
        return res.status(400).json({ error: parsed.error.flatten() });
      }
      const { email, password } = parsed.data;

      const result = await pool.query('SELECT * FROM users WHERE email = $1', [email]);
      const user = result.rows[0];

      if (!user || !user.password_hash) {
        return res.status(401).json({ error: 'Invalid email or password' });
      }

      const valid = await bcrypt.compare(password, user.password_hash);
      if (!valid) {
        return res.status(401).json({ error: 'Invalid email or password' });
      }

      const accessToken = signAccessToken(user.id);
      const refreshToken = signRefreshToken(user.id);

      await pool.query(
        `INSERT INTO refresh_tokens (user_id, token_hash, expires_at)
         VALUES ($1, $2, now() + interval '30 days')`,
        [user.id, hashToken(refreshToken)],
      );

      return res.json({
        user: toPublicUser(user),
        tokens: { accessToken, refreshToken, expiresIn: accessTokenTtlSeconds() },
      });
    }),
  );

  /** Seconds during which a second use of an already-rotated refresh token is treated as a race, not a theft. */
  const REUSE_GRACE_SECONDS = 30;

  router.post(
    '/refresh',
    limiters.refreshPerIp,
    asyncHandler(async (req, res) => {
      const parsed = refreshSchema.safeParse(req.body);
      if (!parsed.success) {
        return res.status(400).json({ error: parsed.error.flatten() });
      }
      const { refreshToken } = parsed.data;

      let payload: { sub: string };
      try {
        payload = jwt.verify(refreshToken, process.env.JWT_REFRESH_SECRET as string) as { sub: string };
      } catch {
        return res.status(401).json({ error: 'Invalid or expired refresh token' });
      }

      // Rotation: a refresh token works once. Using it hands out a new one and revokes the old one.
      const client = await pool.connect();
      try {
        await client.query('BEGIN');
        const stored = await client.query(
          `SELECT id, revoked_at, expires_at > now() AS live,
                  revoked_at < now() - make_interval(secs => $3) AS revoked_long_ago
             FROM refresh_tokens WHERE user_id = $1 AND token_hash = $2 FOR UPDATE`,
          [payload.sub, hashToken(refreshToken), REUSE_GRACE_SECONDS],
        );
        const row = stored.rows[0];
        if (!row) {
          await client.query('ROLLBACK');
          return res.status(401).json({ error: 'Refresh token not recognized or already revoked' });
        }
        if (row.revoked_at) {
          // An old token came back. Right after a rotation that is a retry; later it means a copy was stolen,
          // so every session of this user is ended.
          if (row.revoked_long_ago) {
            await client.query('UPDATE refresh_tokens SET revoked_at = now() WHERE user_id = $1 AND revoked_at IS NULL', [payload.sub]);
          }
          await client.query('COMMIT');
          return res.status(401).json({ error: 'Refresh token not recognized or already revoked' });
        }
        if (!row.live) {
          await client.query('ROLLBACK');
          return res.status(401).json({ error: 'Invalid or expired refresh token' });
        }

        const newRefreshToken = signRefreshToken(payload.sub);
        await client.query('UPDATE refresh_tokens SET revoked_at = now() WHERE id = $1', [row.id]);
        await client.query(
          `INSERT INTO refresh_tokens (user_id, token_hash, expires_at)
           VALUES ($1, $2, now() + interval '30 days')`,
          [payload.sub, hashToken(newRefreshToken)],
        );
        await client.query('COMMIT');

        return res.json({
          accessToken: signAccessToken(payload.sub),
          refreshToken: newRefreshToken,
          expiresIn: accessTokenTtlSeconds(),
        });
      } catch (err) {
        await client.query('ROLLBACK').catch(() => undefined);
        throw err;
      } finally {
        client.release();
      }
    }),
  );

  /** Ends one session: the refresh token it was given is revoked. Always answers 204 (it never says what exists). */
  router.post(
    '/logout',
    asyncHandler(async (req, res) => {
      const parsed = refreshSchema.safeParse(req.body);
      if (!parsed.success) {
        return res.status(400).json({ error: parsed.error.flatten() });
      }
      await pool.query('UPDATE refresh_tokens SET revoked_at = now() WHERE token_hash = $1 AND revoked_at IS NULL', [
        hashToken(parsed.data.refreshToken),
      ]);
      return res.status(204).end();
    }),
  );

  /** Ends every session of the signed-in user (all devices). Access tokens already issued last up to their 15 minutes. */
  router.post(
    '/logout-all',
    verifyAccessToken,
    asyncHandler<AuthedRequest>(async (req, res) => {
      await pool.query('UPDATE refresh_tokens SET revoked_at = now() WHERE user_id = $1 AND revoked_at IS NULL', [req.userId]);
      return res.status(204).end();
    }),
  );

  router.get(
    '/me',
    verifyAccessToken,
    asyncHandler<AuthedRequest>(async (req, res) => {
      const result = await pool.query('SELECT * FROM users WHERE id = $1', [req.userId]);
      const user = result.rows[0];
      if (!user) return res.status(404).json({ error: 'User not found' });
      return res.json({ user: toPublicUser(user) });
    }),
  );

  return router;
}
