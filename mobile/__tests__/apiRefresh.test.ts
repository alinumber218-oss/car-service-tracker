import axios from 'axios';
import { api, setAccessToken, setOnAuthLost } from '../src/services/api';
import { loadRefreshToken, saveRefreshToken } from '../src/services/tokenStore';

// The API answers 401 unless the request carries the token "Bearer new".
function install() {
  const seen: string[] = [];
  api.defaults.adapter = async (config: any) => {
    seen.push(String(config.headers?.Authorization));
    if (config.headers?.Authorization === 'Bearer new') {
      return { data: { ok: true }, status: 200, statusText: 'OK', headers: {}, config };
    }
    const err: any = new Error('Request failed with status code 401');
    err.config = config;
    err.response = { status: 401, data: { error: 'expired' }, config };
    throw err;
  };
  return seen;
}

describe('access token refresh', () => {
  let post: jest.SpyInstance;
  beforeEach(async () => {
    setAccessToken('old');
    setOnAuthLost(null);
    await saveRefreshToken('refresh-1');
    post = jest.spyOn(axios, 'post');
  });
  afterEach(() => post.mockRestore());

  it('refreshes once on a 401 and repeats the request with the new token', async () => {
    const seen = install();
    post.mockResolvedValue({ data: { accessToken: 'new', refreshToken: 'refresh-2' } });
    const res = await api.get('/vehicles');
    expect(res.data).toEqual({ ok: true });
    expect(seen).toEqual(['Bearer old', 'Bearer new']);
    expect(post).toHaveBeenCalledTimes(1);
    expect(post.mock.calls[0][0]).toMatch(/\/auth\/refresh$/);
    expect(post.mock.calls[0][1]).toEqual({ refreshToken: 'refresh-1' });
    // the old refresh token is retired by the server, so the new one must replace it
    expect(await loadRefreshToken()).toBe('refresh-2');
  });

  it('lets two failing requests share one refresh', async () => {
    install();
    post.mockResolvedValue({ data: { accessToken: 'new' } });
    await Promise.all([api.get('/vehicles'), api.get('/service-logs')]);
    expect(post).toHaveBeenCalledTimes(1);
  });

  it('forgets the refresh token and signs out when the server refuses it', async () => {
    install();
    const lost = jest.fn();
    setOnAuthLost(lost);
    post.mockRejectedValue({ response: { status: 401, data: { error: 'revoked' } } });
    await expect(api.get('/vehicles')).rejects.toBeTruthy();
    expect(lost).toHaveBeenCalledTimes(1);
    expect(await loadRefreshToken()).toBeNull();
  });

  it('keeps the login when the server cannot be reached', async () => {
    install();
    await saveRefreshToken('refresh-2');
    const lost = jest.fn();
    setOnAuthLost(lost);
    post.mockRejectedValue({ message: 'Network Error', request: {} });
    await expect(api.get('/vehicles')).rejects.toBeTruthy();
    expect(lost).not.toHaveBeenCalled();
    expect(await loadRefreshToken()).toBe('refresh-2');
  });

  it('does not try to refresh a failed login', async () => {
    install();
    await expect(api.post('/auth/login', {})).rejects.toBeTruthy();
    expect(post).not.toHaveBeenCalled();
  });
});
