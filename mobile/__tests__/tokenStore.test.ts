import { clearRefreshToken, loadRefreshToken, saveRefreshToken } from '../src/services/tokenStore';

describe('tokenStore', () => {
  it('keeps only what it was given and forgets it on clear', async () => {
    expect(await loadRefreshToken()).toBeNull();
    await saveRefreshToken('refresh-abc');
    expect(await loadRefreshToken()).toBe('refresh-abc');
    await clearRefreshToken();
    expect(await loadRefreshToken()).toBeNull();
  });
});
