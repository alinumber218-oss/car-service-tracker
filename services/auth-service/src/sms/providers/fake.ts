import { SmsMessage, SmsProvider } from '../types';

/**
 * Development, tests and staging: nothing is sent. The message is logged (with the code in it, so a person can
 * read it with `kubectl logs`) and kept in `outbox` for tests. Production refuses to start with it unless
 * SMS_ALLOW_FAKE=true (see registry.ts).
 */
export class FakeSmsProvider implements SmsProvider {
  readonly name = 'fake';
  readonly outbox: SmsMessage[] = [];

  async send(message: SmsMessage): Promise<void> {
    this.outbox.push(message);
    if (this.outbox.length > 100) this.outbox.shift();
    // eslint-disable-next-line no-console
    console.log(`[fake-sms] to=${message.to} text=${JSON.stringify(message.text)}`);
  }

  /** The most recent message to this number, for tests. */
  lastTo(to: string): SmsMessage | undefined {
    return [...this.outbox].reverse().find((m) => m.to === to);
  }
}

export const createFakeSmsProvider = () => new FakeSmsProvider();
