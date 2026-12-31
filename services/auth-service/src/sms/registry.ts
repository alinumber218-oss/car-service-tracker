import { SmsProvider, SmsProviderFactory } from './types';

const factories = new Map<string, SmsProviderFactory>();

/** Makes a provider selectable with SMS_PROVIDER=<name>. A new provider is one file plus one call to this. */
export function registerSmsProvider(name: string, factory: SmsProviderFactory): void {
  factories.set(name, factory);
}

export function knownSmsProviders(): string[] {
  return [...factories.keys()].sort();
}

/**
 * Builds the provider named by SMS_PROVIDER (default "fake"). Throws with a clear message when the name is unknown,
 * the provider's own settings are wrong, or the fake provider would be used in production without being allowed.
 * Called once at start-up, so a wrong setting stops the deploy instead of failing at the first login.
 */
export function createSmsProvider(env: NodeJS.ProcessEnv = process.env): SmsProvider {
  const name = (env.SMS_PROVIDER || 'fake').trim();
  const factory = factories.get(name);
  if (!factory) {
    throw new Error(`Unknown SMS_PROVIDER "${name}". Known providers: ${knownSmsProviders().join(', ')}`);
  }
  if (name === 'fake' && env.NODE_ENV === 'production' && env.SMS_ALLOW_FAKE !== 'true') {
    throw new Error(
      'SMS_PROVIDER=fake would drop every real SMS. Choose a real provider, or set SMS_ALLOW_FAKE=true to accept that (staging).',
    );
  }
  return factory(env);
}
