import cors from 'cors';
import express from 'express';
import helmet from 'helmet';
import { errorHandler, notFound } from './middleware/errors';
import { RateLimits, rateLimitsFromEnv } from './rateLimits';
import { createAuthRouter } from './routes/auth';
import { createSmsRouter } from './routes/sms';
import { SmsProvider } from './sms/types';

export function createApp(options: { rateLimits?: RateLimits; smsProvider?: SmsProvider } = {}) {
  const app = express();

  // One proxy (the gateway) sits in front of the service; use the client address it reports, not its own.
  app.set('trust proxy', Number(process.env.TRUST_PROXY_HOPS ?? 1));

  app.use(helmet());
  app.use(cors({ origin: process.env.CORS_ORIGIN || '*' }));
  app.use(express.json());

  app.get('/health', (_req, res) => {
    res.json({ status: 'ok', service: 'auth-service' });
  });

  app.use('/auth', createAuthRouter(options.rateLimits));
  // SMS login exists only when a provider is given (index.ts does that when the sms_login flag is on).
  if (options.smsProvider) app.use('/auth', createSmsRouter(options.smsProvider, options.rateLimits ?? rateLimitsFromEnv()));

  // Keep last
  app.use(notFound);
  app.use(errorHandler);

  return app;
}
