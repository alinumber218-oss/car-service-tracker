import { Request } from 'express';
import { normalizePhone } from './sms/phone';
import rateLimit, { RateLimitRequestHandler } from 'express-rate-limit';

export interface RateLimits {
  windowMs: number;
  /** Register and login requests per client address in one window. */
  authPerIp: number;
  /** Failed logins per e-mail address in one window (successful logins are not counted). */
  loginFailuresPerEmail: number;
  /** Refresh requests per client address in one window. */
  refreshPerIp: number;
  /** SMS requests and code checks per client address in one window. */
  smsPerIp: number;
  /** SMS code requests per phone number in one window (each one costs money and can annoy a real person). */
  smsPerPhone: number;
}

const num = (name: string, fallback: number) => {
  const value = Number(process.env[name]);
  return Number.isFinite(value) && value > 0 ? value : fallback;
};

export function rateLimitsFromEnv(): RateLimits {
  return {
    windowMs: num('RATE_LIMIT_WINDOW_MS', 15 * 60 * 1000),
    authPerIp: num('RATE_LIMIT_AUTH_PER_IP', 30),
    loginFailuresPerEmail: num('RATE_LIMIT_LOGIN_FAILURES_PER_EMAIL', 5),
    refreshPerIp: num('RATE_LIMIT_REFRESH_PER_IP', 60),
    smsPerIp: num('RATE_LIMIT_SMS_PER_IP', 20),
    smsPerPhone: num('RATE_LIMIT_SMS_PER_PHONE', 5),
  };
}

const tooMany = { error: 'Too many attempts. Please wait a few minutes and try again.' };

function limiter(windowMs: number, limit: number, extra: object = {}): RateLimitRequestHandler {
  return rateLimit({ windowMs, limit, standardHeaders: 'draft-7', legacyHeaders: false, message: tooMany, ...extra });
}

/**
 * The counters live in this pod's memory, so with several replicas the real limits are a little higher
 * (each pod counts for itself) and a restart resets them. That is enough to stop password guessing at speed;
 * a shared store (Redis) is only worth adding if abuse shows up.
 */
export function createLimiters(limits: RateLimits) {
  return {
    authPerIp: limiter(limits.windowMs, limits.authPerIp),
    loginPerEmail: limiter(limits.windowMs, limits.loginFailuresPerEmail, {
      skipSuccessfulRequests: true,
      keyGenerator: (req: Request) => String(req.body?.email ?? '').trim().toLowerCase() || req.ip || 'unknown',
    }),
    refreshPerIp: limiter(limits.windowMs, limits.refreshPerIp),
    smsPerIp: limiter(limits.windowMs, limits.smsPerIp),
    smsPerPhone: limiter(limits.windowMs, limits.smsPerPhone, {
      // The number is in the body; a request without a usable one falls back to the address.
      keyGenerator: (req: Request) => normalizePhone(req.body?.phone) ?? req.ip ?? 'unknown',
    }),
  };
}
