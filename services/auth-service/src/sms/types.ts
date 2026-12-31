/**
 * The only thing the rest of the auth-service knows about sending an SMS. A provider takes a finished
 * message and delivers it, or throws SmsDeliveryError. Everything else (codes, expiry, limits) lives
 * outside the provider, so switching provider never touches the login logic.
 */
export interface SmsMessage {
  /** Destination in E.164 form, e.g. +4915112345678. */
  to: string;
  /** The finished text. The provider must not add to it or log it (the fake provider is the one exception). */
  text: string;
}

export interface SmsProvider {
  /** The name it is selected by (SMS_PROVIDER). */
  readonly name: string;
  send(message: SmsMessage): Promise<void>;
}

/** Thrown by a provider when the message could not be handed over. The message must not contain secrets. */
export class SmsDeliveryError extends Error {
  constructor(message: string) {
    super(message);
    this.name = 'SmsDeliveryError';
  }
}

/** Builds a provider from the process environment. Throw a plain Error for missing or invalid settings. */
export type SmsProviderFactory = (env: NodeJS.ProcessEnv) => SmsProvider;
