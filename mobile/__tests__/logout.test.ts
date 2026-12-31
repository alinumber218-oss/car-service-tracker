import { api, setAccessToken } from '../src/services/api';
import { logout } from '../src/services/authApi';
import { loadRefreshToken, saveRefreshToken } from '../src/services/tokenStore';

describe('logout', () => {
  beforeEach(async () => {
    setAccessToken('access');
    await saveRefreshToken('refresh-1');
  });

  it('tells the server and forgets the tokens', async () => {
    const calls: any[] = [];
    api.defaults.adapter = async (config: any) => {
      calls.push({ url: config.url, body: JSON.parse(config.data) });
      return { data: '', status: 204, statusText: 'No Content', headers: {}, config };
    };
    await logout();
    expect(calls).toEqual([{ url: '/auth/logout', body: { refreshToken: 'refresh-1' } }]);
    expect(await loadRefreshToken()).toBeNull();
  });

  it('forgets the tokens even when the server cannot be reached', async () => {
    api.defaults.adapter = async () => {
      throw new Error('Network Error');
    };
    await expect(logout()).resolves.toBeUndefined();
    expect(await loadRefreshToken()).toBeNull();
  });
});
