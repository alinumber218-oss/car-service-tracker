import cors from 'cors';
import express from 'express';
import helmet from 'helmet';
import { errorHandler, notFound } from './middleware/errors';
import serviceLogRoutes from './routes/serviceLogs';
import vehicleRoutes from './routes/vehicles';

export function createApp() {
  const app = express();

  app.use(helmet());
  app.use(cors({ origin: process.env.CORS_ORIGIN || '*' }));
  app.use(express.json());

  app.get('/health', (_req, res) => {
    res.json({ status: 'ok', service: 'core-service' });
  });

  app.use('/vehicles', vehicleRoutes);
  app.use('/service-logs', serviceLogRoutes);

  // Keep last
  app.use(notFound);
  app.use(errorHandler);

  return app;
}
