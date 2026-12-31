import { api, restoreAccessToken, setAccessToken } from './api';
import { clearRefreshToken, loadRefreshToken, saveRefreshToken } from './tokenStore';

export interface LoginPayload {
  email: string;
  password: string;
}

export interface RegisterPayload extends LoginPayload {
  displayName?: string;
}

async function keepTokens(data: any) {
  setAccessToken(data.tokens.accessToken);
  await saveRefreshToken(data.tokens.refreshToken);
}

export async function login(payload: LoginPayload) {
  const { data } = await api.post('/auth/login', payload);
  await keepTokens(data);
  return data;
}

export async function register(payload: RegisterPayload) {
  const { data } = await api.post('/auth/register', payload);
  await keepTokens(data);
  return data;
}

export async function fetchMe() {
  const { data } = await api.get('/auth/me');
  return data.user;
}

/** At app start: true when the phone still holds a valid login. */
export function restoreSession(): Promise<boolean> {
  return restoreAccessToken();
}

/**
 * Ends this session. The server is told so the refresh token stops working everywhere, but the phone forgets its
 * tokens even when the server cannot be reached.
 */
export async function logout() {
  const refreshToken = await loadRefreshToken();
  setAccessToken(null);
  await clearRefreshToken();
  if (refreshToken) {
    try {
      await api.post('/auth/logout', { refreshToken }, { timeout: 5000 });
    } catch {
      // offline: the token expires on its own after 30 days
    }
  }
}
