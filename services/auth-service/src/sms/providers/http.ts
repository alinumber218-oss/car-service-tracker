import { SmsDeliveryError, SmsMessage, SmsProvider } from '../types';

/**
 * A provider for any service that sends an SMS through an HTTP call (Twilio, Vonage, MessageBird, Sinch, a
 * national gateway, your own relay...). Nothing provider-specific is in the code: the request is described by
 * settings, so changing provider means changing settings, not code.
 *
 *   SMS_HTTP_URL           required. https:// in production.
 *   SMS_HTTP_METHOD        default POST
 *   SMS_HTTP_CONTENT_TYPE  "json" (default) or "form"
 *   SMS_HTTP_BODY          required. Template with {{to}}, {{text}} and {{from}}:
 *                            json:  {"to":"{{to}}","from":"{{from}}","message":"{{text}}"}
 *                            form:  To={{to}}&From={{from}}&Body={{text}}
 *   SMS_HTTP_HEADERS       JSON object, normally holds the credentials, so it belongs in Vault:
 *                            {"Authorization":"Bearer <key>"}
 *   SMS_FROM               value of {{from}} (sender id or number)
 *   SMS_HTTP_TIMEOUT_MS    default 5000
 *
 * Any 2xx answer counts as delivered. Anything else, a timeout or a redirect is a SmsDeliveryError; its message never
 * contains the URL, the headers, the number or the text.
 */
export class HttpSmsProvider implements SmsProvider {
  readonly name = 'http';
  private readonly url: URL;
  private readonly method: string;
  private readonly form: boolean;
  private readonly bodyTemplate: string;
  private readonly jsonTemplate: unknown;
  private readonly headers: Record<string, string>;
  private readonly from: string;
  private readonly timeoutMs: number;

  constructor(env: NodeJS.ProcessEnv) {
    const rawUrl = env.SMS_HTTP_URL;
    if (!rawUrl) throw new Error('SMS_PROVIDER=http needs SMS_HTTP_URL');
    try {
      this.url = new URL(rawUrl);
    } catch {
      throw new Error('SMS_HTTP_URL is not a valid URL');
    }
    if (this.url.protocol !== 'https:' && env.NODE_ENV === 'production') {
      throw new Error('SMS_HTTP_URL must use https:// in production');
    }
    if (this.url.protocol !== 'https:' && this.url.protocol !== 'http:') {
      throw new Error('SMS_HTTP_URL must be an http(s) URL');
    }
    this.method = (env.SMS_HTTP_METHOD || 'POST').toUpperCase();

    const type = (env.SMS_HTTP_CONTENT_TYPE || 'json').toLowerCase();
    if (type !== 'json' && type !== 'form') throw new Error('SMS_HTTP_CONTENT_TYPE must be "json" or "form"');
    this.form = type === 'form';

    this.bodyTemplate = env.SMS_HTTP_BODY ?? '';
    if (!this.bodyTemplate) throw new Error('SMS_PROVIDER=http needs SMS_HTTP_BODY');
    if (!this.form) {
      try {
        this.jsonTemplate = JSON.parse(this.bodyTemplate);
      } catch {
        throw new Error('SMS_HTTP_BODY is not valid JSON');
      }
    }

    try {
      const parsed = env.SMS_HTTP_HEADERS ? JSON.parse(env.SMS_HTTP_HEADERS) : {};
      if (parsed === null || typeof parsed !== 'object' || Array.isArray(parsed)) throw new Error();
      this.headers = Object.fromEntries(Object.entries(parsed).map(([k, v]) => [k, String(v)]));
    } catch {
      throw new Error('SMS_HTTP_HEADERS must be a JSON object');
    }
    this.from = env.SMS_FROM ?? '';
    const timeout = Number(env.SMS_HTTP_TIMEOUT_MS);
    this.timeoutMs = Number.isFinite(timeout) && timeout > 0 ? timeout : 5000;
  }

  private fill(template: string, message: SmsMessage): string {
    const values: Record<string, string> = { to: message.to, text: message.text, from: this.from };
    return template.replace(/\{\{(to|text|from)\}\}/g, (_m, key: string) => values[key]);
  }

  /** Placeholders are replaced inside the string VALUES of the parsed template, so a text can never break the JSON. */
  private fillJson(node: unknown, message: SmsMessage): unknown {
    if (typeof node === 'string') return this.fill(node, message);
    if (Array.isArray(node)) return node.map((n) => this.fillJson(n, message));
    if (node && typeof node === 'object') {
      return Object.fromEntries(Object.entries(node).map(([k, v]) => [k, this.fillJson(v, message)]));
    }
    return node;
  }

  private buildBody(message: SmsMessage): { body: string; contentType: string } {
    if (this.form) {
      const params = new URLSearchParams();
      for (const pair of this.bodyTemplate.split('&')) {
        const i = pair.indexOf('=');
        if (i > 0) params.set(pair.slice(0, i), this.fill(decodeURIComponent(pair.slice(i + 1)), message));
      }
      return { body: params.toString(), contentType: 'application/x-www-form-urlencoded' };
    }
    return { body: JSON.stringify(this.fillJson(this.jsonTemplate, message)), contentType: 'application/json' };
  }

  async send(message: SmsMessage): Promise<void> {
    const { body, contentType } = this.buildBody(message);
    let res: Response;
    try {
      res = await fetch(this.url, {
        method: this.method,
        headers: { 'Content-Type': contentType, ...this.headers },
        body: this.method === 'GET' ? undefined : body,
        redirect: 'error',
        signal: AbortSignal.timeout(this.timeoutMs),
      });
    } catch {
      throw new SmsDeliveryError('the SMS provider could not be reached');
    }
    // Drain the body so the connection is released; its content is never used or logged.
    await res.arrayBuffer().catch(() => undefined);
    if (!res.ok) throw new SmsDeliveryError(`the SMS provider answered HTTP ${res.status}`);
  }
}

export const createHttpSmsProvider = (env: NodeJS.ProcessEnv) => new HttpSmsProvider(env);
