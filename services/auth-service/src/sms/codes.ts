import crypto from 'crypto';

export const CODE_LENGTH = 6;
export const CODE_TTL_SECONDS = 5 * 60;
/** Wrong guesses allowed per code; after that the code is dead and a new one must be requested. */
export const MAX_ATTEMPTS = 5;
/** A new code for the same number is not sent within this time of the previous one. */
export const RESEND_COOLDOWN_SECONDS = 60;

export function generateCode(): string {
  return String(crypto.randomInt(0, 10 ** CODE_LENGTH)).padStart(CODE_LENGTH, '0');
}

/**
 * Only a keyed hash of the code is stored, bound to the number and the purpose, so a copy of the table is not a list of
 * valid codes. The key is derived from JWT_REFRESH_SECRET (already in Vault), so no extra secret is needed.
 */
export function hashCode(purpose: 'login' | 'link', phone: string, code: string): string {
  const key = crypto.createHash('sha256').update(`sms-code:${process.env.JWT_REFRESH_SECRET}`).digest();
  return crypto.createHmac('sha256', key).update(`${purpose}:${phone}:${code}`).digest('hex');
}

export function codesMatch(expectedHash: string, purpose: 'login' | 'link', phone: string, code: string): boolean {
  const actual = Buffer.from(hashCode(purpose, phone, code), 'hex');
  const expected = Buffer.from(expectedHash, 'hex');
  return actual.length === expected.length && crypto.timingSafeEqual(actual, expected);
}

export function smsText(code: string): string {
  return `Your Car Service Tracker code is ${code}. It expires in ${CODE_TTL_SECONDS / 60} minutes. Never share it.`;
}
