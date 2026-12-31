import axios from 'axios';
import { clearRefreshToken, loadRefreshToken, saveRefreshToken } from './tokenStore';

/**
 * Base URL for the API Gateway.
 *
 * IMPORTANT for Android emulator: "localhost" from the emulator's
 * perspective is the emulator itself, not your host machine. Use
 * 10.0.2.2 instead when running against services on your own computer
 * (docker-compose or `kubectl port-forward`). See mobile/README.md
 * "Connecting to the backend from the emulator" for details.
 *
 *   Android emulator:  http://10.0.2.2:8080
 *   iOS simulator:     http://localhost:8080  (simulator shares the host's network)
 *   Physical device:   http://<your-computer-LAN-IP>:8080
 */
const BASE_URL = process.env.API_BASE_URL || 'http://10.0.2.2:8080';

export const api = axios.create({
  baseURL: BASE_URL,
  timeout: 10000,
});

let accessToken: string | null = null;
let onAuthLost: (() => void) | null = null;

export function setAccessToken(token: string | null) {
  accessToken = token;
}

/** The app registers one callback that sends the user back to the login screen. */
export function setOnAuthLost(callback: (() => void) | null) {
  onAuthLost = callback;
}

api.interceptors.request.use((config) => {
  if (accessToken) {
    config.headers = config.headers ?? {};
    config.headers.Authorization = `Bearer ${accessToken}`;
  }
  return config;
});

type RefreshResult = { token: string } | { denied: boolean };
let refreshing: Promise<RefreshResult> | null = null;

/**
 * Trades the stored refresh token for a new access token. Several requests failing at once share one refresh.
 * "denied": the server refused the refresh token (it is deleted from the Keychain). Otherwise the server could not
 * be reached and the token is kept, so the user is not logged out by a bad connection.
 */
function refreshAccessToken(): Promise<RefreshResult> {
  if (!refreshing) {
    refreshing = (async (): Promise<RefreshResult> => {
      const refreshToken = await loadRefreshToken();
      if (!refreshToken) {return { denied: true };}
      try {
        // A plain axios call: the interceptors below must not see this request.
        const { data } = await axios.post(`${BASE_URL}/auth/refresh`, { refreshToken }, { timeout: 10000 });
        setAccessToken(data.accessToken);
        // The server hands out a new refresh token every time and retires the one we sent: keep the new one.
        if (typeof data.refreshToken === 'string') {
          await saveRefreshToken(data.refreshToken);
        }
        return { token: data.accessToken as string };
      } catch (err: any) {
        const status = err?.response?.status;
        if (status === 401 || status === 400) {
          await clearRefreshToken();
          return { denied: true };
        }
        return { denied: false };
      }
    })().finally(() => {
      refreshing = null;
    });
  }
  return refreshing;
}

/** At app start: returns true when a stored refresh token gave us a working access token. */
export async function restoreAccessToken(): Promise<boolean> {
  const result = await refreshAccessToken();
  return 'token' in result;
}

const NO_REFRESH = /^\/auth\/(login|register|refresh)/;

api.interceptors.response.use(
  (response) => response,
  async (error) => {
    const config = error?.config as any;
    if (error?.response?.status === 401 && config && !config._retried && !NO_REFRESH.test(config.url ?? '')) {
      config._retried = true;
      const result = await refreshAccessToken();
      if ('token' in result) {
        config.headers = config.headers ?? {};
        config.headers.Authorization = `Bearer ${result.token}`;
        return api(config);
      }
      if (result.denied) {
        setAccessToken(null);
        onAuthLost?.();
      }
    }
    return Promise.reject(error);
  },
);
