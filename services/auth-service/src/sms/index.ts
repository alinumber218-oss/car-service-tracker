import { createFakeSmsProvider } from './providers/fake';
import { createHttpSmsProvider } from './providers/http';
import { registerSmsProvider } from './registry';

// The built-in providers. To add one: write src/sms/providers/<name>.ts that implements SmsProvider and add its
// registerSmsProvider line here; then select it with SMS_PROVIDER=<name>. Most services need no new file at all:
// the "http" provider is configured with settings only (see providers/http.ts and docs/SMS.md).
registerSmsProvider('fake', () => createFakeSmsProvider());
registerSmsProvider('http', createHttpSmsProvider);

export { createSmsProvider, knownSmsProviders, registerSmsProvider } from './registry';
export { FakeSmsProvider } from './providers/fake';
export { SmsDeliveryError } from './types';
export type { SmsMessage, SmsProvider, SmsProviderFactory } from './types';
