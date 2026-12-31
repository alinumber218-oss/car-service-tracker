import http from 'http';
import { AddressInfo } from 'net';
import { CODE_LENGTH, codesMatch, generateCode, hashCode } from './codes';
import { normalizePhone } from './phone';
import { createSmsProvider, FakeSmsProvider, knownSmsProviders, registerSmsProvider, SmsDeliveryError } from './index';
import { HttpSmsProvider } from './providers/http';

describe('normalizePhone', () => {
  it('accepts E.164 and strips separators', () => {
    expect(normalizePhone('+49 151 1234-5678')).toBe('+4915112345678');
    expect(normalizePhone(' +1 (415) 555.0100 ')).toBe('+14155550100');
  });
  it.each(['0151 1234567', '4915112345678', '+0123456789', '+12', '+1234567890123456', 'abc', '', 42, null])('refuses %p', (v) => {
    expect(normalizePhone(v)).toBeNull();
  });
});

describe('codes', () => {
  beforeEach(() => { process.env.JWT_REFRESH_SECRET = 'secret-a'; });

  it('are six digits, including leading zeros', () => {
    for (let i = 0; i < 200; i++) expect(generateCode()).toMatch(new RegExp(`^\\d{${CODE_LENGTH}}$`));
  });
  it('match only for the same purpose, number and code', () => {
    const h = hashCode('login', '+4915112345678', '123456');
    expect(codesMatch(h, 'login', '+4915112345678', '123456')).toBe(true);
    expect(codesMatch(h, 'login', '+4915112345678', '123457')).toBe(false);
    expect(codesMatch(h, 'link', '+4915112345678', '123456')).toBe(false);
    expect(codesMatch(h, 'login', '+4915112345679', '123456')).toBe(false);
  });
  it('depend on the server secret, and the hash does not contain the code', () => {
    const h = hashCode('login', '+4915112345678', '123456');
    process.env.JWT_REFRESH_SECRET = 'secret-b';
    expect(codesMatch(h, 'login', '+4915112345678', '123456')).toBe(false);
    expect(h).not.toContain('123456');
  });
});

describe('provider registry', () => {
  it('selects the fake provider by default and refuses unknown names', () => {
    expect(createSmsProvider({} as NodeJS.ProcessEnv).name).toBe('fake');
    expect(() => createSmsProvider({ SMS_PROVIDER: 'nope' } as NodeJS.ProcessEnv)).toThrow(/Unknown SMS_PROVIDER "nope".*fake.*http/);
  });
  it('refuses the fake provider in production unless it is allowed', () => {
    expect(() => createSmsProvider({ NODE_ENV: 'production' } as NodeJS.ProcessEnv)).toThrow(/SMS_ALLOW_FAKE/);
    expect(createSmsProvider({ NODE_ENV: 'production', SMS_ALLOW_FAKE: 'true' } as NodeJS.ProcessEnv).name).toBe('fake');
  });
  it('lets a new provider be added with one call, and selected by name', async () => {
    const sent: string[] = [];
    registerSmsProvider('acme', () => ({ name: 'acme', send: async (m) => { sent.push(m.to); } }));
    expect(knownSmsProviders()).toContain('acme');
    const p = createSmsProvider({ SMS_PROVIDER: 'acme' } as NodeJS.ProcessEnv);
    await p.send({ to: '+4915112345678', text: 'x' });
    expect(sent).toEqual(['+4915112345678']);
  });
  it('fake provider keeps what it was given', async () => {
    const fake = new FakeSmsProvider();
    jest.spyOn(console, 'log').mockImplementation(() => undefined);
    await fake.send({ to: '+4915112345678', text: 'code 111111' });
    expect(fake.lastTo('+4915112345678')?.text).toContain('111111');
    expect(fake.lastTo('+49000')).toBeUndefined();
  });
});

describe('http provider', () => {
  let server: http.Server;
  let url: string;
  let seen: { method?: string; headers: http.IncomingHttpHeaders; body: string }[];
  let status = 200;

  beforeAll(async () => {
    server = http.createServer((req, res) => {
      let body = '';
      req.on('data', (c) => (body += c));
      req.on('end', () => {
        seen.push({ method: req.method, headers: req.headers, body });
        res.statusCode = status;
        res.end('{}');
      });
    });
    await new Promise<void>((r) => server.listen(0, '127.0.0.1', r));
    url = `http://127.0.0.1:${(server.address() as AddressInfo).port}/send`;
  });
  afterAll(() => new Promise<void>((r) => server.close(() => r())));
  beforeEach(() => { seen = []; status = 200; });

  const env = (extra: Record<string, string>) => ({ SMS_HTTP_URL: url, ...extra }) as unknown as NodeJS.ProcessEnv;

  it('sends a JSON body with the placeholders filled and the configured headers', async () => {
    const p = new HttpSmsProvider(env({
      SMS_HTTP_BODY: '{"to":"{{to}}","from":"{{from}}","message":"{{text}}","n":1}',
      SMS_HTTP_HEADERS: '{"Authorization":"Bearer k"}',
      SMS_FROM: 'CarApp',
    }));
    await p.send({ to: '+4915112345678', text: 'Code "1" \\ 2' });
    expect(seen[0].method).toBe('POST');
    expect(seen[0].headers.authorization).toBe('Bearer k');
    expect(seen[0].headers['content-type']).toBe('application/json');
    expect(JSON.parse(seen[0].body)).toEqual({ to: '+4915112345678', from: 'CarApp', message: 'Code "1" \\ 2', n: 1 });
  });

  it('sends a form body, encoding the values', async () => {
    const p = new HttpSmsProvider(env({ SMS_HTTP_CONTENT_TYPE: 'form', SMS_HTTP_BODY: 'To={{to}}&From={{from}}&Body={{text}}', SMS_FROM: 'Car' }));
    await p.send({ to: '+4915112345678', text: 'a&b=c d' });
    const form = new URLSearchParams(seen[0].body);
    expect(form.get('To')).toBe('+4915112345678');
    expect(form.get('Body')).toBe('a&b=c d');
    expect(form.get('From')).toBe('Car');
    expect(seen[0].headers['content-type']).toBe('application/x-www-form-urlencoded');
  });

  it('reports a non-2xx answer without leaking the number, text or credentials', async () => {
    status = 500;
    const p = new HttpSmsProvider(env({ SMS_HTTP_BODY: '{"to":"{{to}}"}', SMS_HTTP_HEADERS: '{"Authorization":"Bearer topsecret"}' }));
    const err = await p.send({ to: '+4915112345678', text: 'code 999999' }).catch((e) => e);
    expect(err).toBeInstanceOf(SmsDeliveryError);
    expect(err.message).toBe('the SMS provider answered HTTP 500');
    expect(err.message).not.toMatch(/topsecret|4915112345678|999999|127\.0\.0\.1/);
  });

  it('reports an unreachable provider', async () => {
    const p = new HttpSmsProvider({ SMS_HTTP_URL: 'http://127.0.0.1:1/x', SMS_HTTP_BODY: '{}', SMS_HTTP_TIMEOUT_MS: '500' } as unknown as NodeJS.ProcessEnv);
    await expect(p.send({ to: '+4915112345678', text: 'x' })).rejects.toThrow('the SMS provider could not be reached');
  });

  it('refuses wrong settings when it is created', () => {
    const bad = (e: Record<string, string>) => () => new HttpSmsProvider(e as unknown as NodeJS.ProcessEnv);
    expect(bad({})).toThrow(/SMS_HTTP_URL/);
    expect(bad({ SMS_HTTP_URL: 'nope', SMS_HTTP_BODY: '{}' })).toThrow(/not a valid URL/);
    expect(bad({ SMS_HTTP_URL: url })).toThrow(/SMS_HTTP_BODY/);
    expect(bad({ SMS_HTTP_URL: url, SMS_HTTP_BODY: '{oops' })).toThrow(/not valid JSON/);
    expect(bad({ SMS_HTTP_URL: url, SMS_HTTP_BODY: '{}', SMS_HTTP_HEADERS: '[1]' })).toThrow(/JSON object/);
    expect(bad({ SMS_HTTP_URL: url, SMS_HTTP_BODY: '{}', SMS_HTTP_CONTENT_TYPE: 'xml' })).toThrow(/json" or "form/);
    expect(bad({ SMS_HTTP_URL: url, SMS_HTTP_BODY: '{}', NODE_ENV: 'production' })).toThrow(/https/);
  });
});
