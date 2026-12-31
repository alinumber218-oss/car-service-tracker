// Must be the first import: loads .env before anything reads process.env
// (the database pool reads its connection string when it is created).
import 'dotenv/config';
import { createApp } from './app';
import { assertConfig } from './config';
import { isEnabled } from './features';
import { createSmsProvider } from './sms';

try {
  assertConfig();
} catch (err) {
  // eslint-disable-next-line no-console
  console.error((err as Error).message);
  process.exit(1);
}

// A wrong SMS setting stops the start-up (and so the deploy rolls back) instead of failing at the first login.
let smsProvider;
if (isEnabled('sms_login')) {
  try {
    smsProvider = createSmsProvider();
  } catch (err) {
    // eslint-disable-next-line no-console
    console.error((err as Error).message);
    process.exit(1);
  }
  // eslint-disable-next-line no-console
  console.log(`SMS login is on (provider: ${smsProvider.name})`);
}

const port = process.env.PORT || 4001;
createApp({ smsProvider }).listen(port, () => {
  // eslint-disable-next-line no-console
  console.log(`auth-service listening on port ${port}`);
});
