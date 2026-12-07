// Must be the first import: loads .env before anything reads process.env
// (the database pool reads its connection string when it is created).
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

const port = process.env.PORT || 4001;
createApp().listen(port, () => {
  // eslint-disable-next-line no-console
  console.log(`auth-service listening on port ${port}`);
});
