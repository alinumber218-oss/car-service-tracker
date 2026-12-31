import { Request, Response, Router } from 'express';
import { z } from 'zod';
import { pool } from '../db/pool';
import { asyncHandler } from '../middleware/asyncHandler';
import { AuthedRequest, verifyAccessToken } from '../middleware/verifyToken';
import { createLimiters, RateLimits } from '../rateLimits';
import { startSession } from '../session';
import { CODE_TTL_SECONDS, MAX_ATTEMPTS, RESEND_COOLDOWN_SECONDS, codesMatch, generateCode, hashCode, smsText } from '../sms/codes';
import { normalizePhone } from '../sms/phone';
import { SmsProvider } from '../sms/types';

type Purpose = 'login' | 'link';

const phoneSchema = z.object({ phone: z.string().max(40) });
const verifySchema = z.object({ phone: z.string().max(40), code: z.string().regex(/^\d{6}$/, 'The code has 6 digits') });

const ACCEPTED = { message: 'If the number can receive a code, one is on its way.' };
const BAD_CODE = { error: 'Invalid or expired code' };
const BAD_PHONE = { error: 'Enter the phone number in international form, e.g. +4915112345678' };

function publicUser(row: any) {
  return {
    id: row.id,
    email: row.email,
    displayName: row.display_name,
    authProvider: row.auth_provider,
    emailVerified: row.email_verified,
    phoneLast4: row.phone ? String(row.phone).slice(-4) : null,
    createdAt: row.created_at,
  };
}

/**
 * Creates a code for this number and purpose and sends it. Returns without sending when the last code was sent
 * less than RESEND_COOLDOWN_SECONDS ago. A failure of the provider is logged (without number or text) and
 * swallowed: the caller answers the same either way, so the response never tells whether a number is known.
 */
async function issueCode(provider: SmsProvider, purpose: Purpose, phone: string, userId: string | null): Promise<void> {
  const recent = await pool.query(
    `SELECT 1 FROM sms_codes WHERE phone = $1 AND purpose = $2 AND created_at > now() - make_interval(secs => $3)`,
    [phone, purpose, RESEND_COOLDOWN_SECONDS],
  );
  if (recent.rows.length > 0) return;

  const code = generateCode();
  const client = await pool.connect();
  try {
    await client.query('BEGIN');
    // One live code per number and purpose: asking again replaces the old one.
    await client.query('DELETE FROM sms_codes WHERE phone = $1 AND purpose = $2', [phone, purpose]);
    await client.query(
      `INSERT INTO sms_codes (phone, purpose, user_id, code_hash, expires_at)
       VALUES ($1, $2, $3, $4, now() + make_interval(secs => $5))`,
      [phone, purpose, userId, hashCode(purpose, phone, code), CODE_TTL_SECONDS],
    );
    await client.query('COMMIT');
  } catch (err) {
    await client.query('ROLLBACK').catch(() => undefined);
    throw err;
  } finally {
    client.release();
  }

  try {
    await provider.send({ to: phone, text: smsText(code) });
  } catch (err) {
    // eslint-disable-next-line no-console
    console.error(`SMS delivery failed (provider ${provider.name}, purpose ${purpose}): ${(err as Error).message}`);
  }
}

/**
 * Checks a code. The attempt is counted first, in one statement, so parallel guesses cannot exceed MAX_ATTEMPTS.
 * Returns the code row when it is right (and removes it: a code works once), otherwise null.
 */
async function consumeCode(purpose: Purpose, phone: string, code: string, userId: string | null) {
  const counted = await pool.query(
    `UPDATE sms_codes SET attempts = attempts + 1
      WHERE id = (SELECT id FROM sms_codes
                   WHERE phone = $1 AND purpose = $2 AND expires_at > now() AND attempts < $3
                     AND user_id IS NOT DISTINCT FROM $4
                   ORDER BY created_at DESC LIMIT 1)
      RETURNING id, code_hash`,
    [phone, purpose, MAX_ATTEMPTS, userId],
  );
  const row = counted.rows[0];
  if (!row || !codesMatch(row.code_hash, purpose, phone, code)) return null;
  const deleted = await pool.query('DELETE FROM sms_codes WHERE id = $1 RETURNING id', [row.id]);
  return deleted.rows.length === 1 ? row : null; // lost a race with a parallel correct guess: only one wins
}

export function createSmsRouter(provider: SmsProvider, limits: RateLimits) {
  const router = Router();
  const limiters = createLimiters(limits);

  const parse = <T extends z.ZodTypeAny>(schema: T, req: Request, res: Response): z.infer<T> | null => {
    const parsed = schema.safeParse(req.body);
    if (!parsed.success) {
      res.status(400).json({ error: parsed.error.flatten() });
      return null;
    }
    return parsed.data;
  };

  // --- Login with a number that is already linked to an account -----------------------------------------------

  router.post(
    '/sms/request',
    limiters.smsPerIp,
    limiters.smsPerPhone,
    asyncHandler(async (req, res) => {
      const body = parse(phoneSchema, req, res);
      if (!body) return undefined;
      const phone = normalizePhone(body.phone);
      if (!phone) return res.status(400).json(BAD_PHONE);

      const user = await pool.query('SELECT id FROM users WHERE phone = $1', [phone]);
      if (user.rows.length > 0) await issueCode(provider, 'login', phone, null);
      return res.status(202).json(ACCEPTED);
    }),
  );

  router.post(
    '/sms/verify',
    limiters.smsPerIp,
    asyncHandler(async (req, res) => {
      const body = parse(verifySchema, req, res);
      if (!body) return undefined;
      const phone = normalizePhone(body.phone);
      if (!phone) return res.status(400).json(BAD_PHONE);

      const ok = await consumeCode('login', phone, body.code, null);
      if (!ok) return res.status(401).json(BAD_CODE);
      const user = await pool.query('SELECT * FROM users WHERE phone = $1', [phone]);
      if (user.rows.length === 0) return res.status(401).json(BAD_CODE);
      return res.json({ user: publicUser(user.rows[0]), tokens: await startSession(user.rows[0].id) });
    }),
  );

  // --- Link a number to the signed-in account ------------------------------------------------------------------

  router.post(
    '/phone',
    verifyAccessToken,
    limiters.smsPerIp,
    limiters.smsPerPhone,
    asyncHandler<AuthedRequest>(async (req, res) => {
      const body = parse(phoneSchema, req, res);
      if (!body) return undefined;
      const phone = normalizePhone(body.phone);
      if (!phone) return res.status(400).json(BAD_PHONE);

      // A number that belongs to someone else gets no code and the same answer, so this cannot be used to look numbers up.
      const taken = await pool.query('SELECT 1 FROM users WHERE phone = $1 AND id <> $2', [phone, req.userId]);
      if (taken.rows.length === 0) await issueCode(provider, 'link', phone, req.userId as string);
      return res.status(202).json(ACCEPTED);
    }),
  );

  router.post(
    '/phone/verify',
    verifyAccessToken,
    limiters.smsPerIp,
    asyncHandler<AuthedRequest>(async (req, res) => {
      const body = parse(verifySchema, req, res);
      if (!body) return undefined;
      const phone = normalizePhone(body.phone);
      if (!phone) return res.status(400).json(BAD_PHONE);

      const ok = await consumeCode('link', phone, body.code, req.userId as string);
      if (!ok) return res.status(401).json(BAD_CODE);
      try {
        const updated = await pool.query(
          `UPDATE users SET phone = $1, phone_verified_at = now(), updated_at = now() WHERE id = $2 RETURNING *`,
          [phone, req.userId],
        );
        if (updated.rows.length === 0) return res.status(404).json({ error: 'User not found' });
        return res.json({ user: publicUser(updated.rows[0]) });
      } catch (err: any) {
        // 23505: the number was linked to another account while the code was in flight.
        if (err?.code === '23505') return res.status(409).json({ error: 'This number cannot be linked' });
        throw err;
      }
    }),
  );

  /** Removes the number. Refused when the account has no password, so it cannot lock itself out. */
  router.delete(
    '/phone',
    verifyAccessToken,
    asyncHandler<AuthedRequest>(async (req, res) => {
      const result = await pool.query(
        `UPDATE users SET phone = NULL, phone_verified_at = NULL, updated_at = now()
          WHERE id = $1 AND password_hash IS NOT NULL RETURNING id`,
        [req.userId],
      );
      if (result.rows.length === 0) return res.status(409).json({ error: 'The number is the only way to sign in to this account' });
      return res.status(204).end();
    }),
  );

  return router;
}
