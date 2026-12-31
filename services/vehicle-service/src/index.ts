// Must be the first import: loads .env before anything reads process.env
// (the database pools read their connection strings when they are created).
import 'dotenv/config';
import { createApp } from './app';
import { assertConfig } from './config';

try {
  assertConfig();
} catch (err) {
  // eslint-disable-next-line no-console
  console.error((err as Error).message);
  process.exit(1);
}

const port = process.env.PORT || 4002;
createApp().listen(port, () => {
  // eslint-disable-next-line no-console
  console.log(`vehicle-service listening on port ${port}`);
});
