import { pool } from './db/pool';
import { accessTokenTtlSeconds, hashToken, signAccessToken, signRefreshToken } from './tokens';

/** Starts a session for a user who has proved who they are (by whatever method): new access and refresh token. */
export async function startSession(userId: string) {
  const accessToken = signAccessToken(userId);
  const refreshToken = signRefreshToken(userId);
  await pool.query(
    `INSERT INTO refresh_tokens (user_id, token_hash, expires_at) VALUES ($1, $2, now() + interval '30 days')`,
    [userId, hashToken(refreshToken)],
  );
  return { accessToken, refreshToken, expiresIn: accessTokenTtlSeconds() };
}
