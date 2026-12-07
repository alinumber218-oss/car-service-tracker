import express from 'express';
import request from 'supertest';
import { asyncHandler } from './asyncHandler';
import { errorHandler, notFound } from './errors';

function makeApp() {
  const app = express();
  app.use(express.json());
  app.get('/boom', asyncHandler(async () => {
    throw new Error('database exploded');
  }));
  app.get('/fine', asyncHandler(async (_req, res) => {
    res.json({ ok: true });
  }));
  app.use(notFound);
  app.use(errorHandler);
  return app;
}

beforeEach(() => {
  jest.spyOn(console, 'error').mockImplementation(() => undefined);
});
afterEach(() => jest.restoreAllMocks());

describe('error handling', () => {
  it('turns a rejected async handler into a 500 instead of crashing', async () => {
    const res = await request(makeApp()).get('/boom');
    expect(res.status).toBe(500);
    expect(res.body).toEqual({ error: 'Internal server error' });
  });

  it('does not leak the internal error message', async () => {
    const res = await request(makeApp()).get('/boom');
    expect(JSON.stringify(res.body)).not.toContain('exploded');
  });

  it('keeps serving requests after an error', async () => {
    const app = makeApp();
    await request(app).get('/boom');
    const res = await request(app).get('/fine');
    expect(res.status).toBe(200);
  });

  it('answers 400 for malformed JSON', async () => {
    const res = await request(makeApp()).post('/fine').set('Content-Type', 'application/json').send('{"broken"');
    expect(res.status).toBe(400);
    expect(res.body).toEqual({ error: 'Malformed JSON body' });
  });

  it('answers 404 JSON for unknown routes', async () => {
    const res = await request(makeApp()).get('/nope');
    expect(res.status).toBe(404);
    expect(res.body).toEqual({ error: 'Not found' });
  });
});
