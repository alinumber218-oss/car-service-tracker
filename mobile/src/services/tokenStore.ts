import * as Keychain from 'react-native-keychain';

/**
 * Only the refresh token is kept on the phone, in the iOS Keychain / Android Keystore (never in plain
 * storage). The short-lived access token lives in memory only (see api.ts).
 */
const SERVICE = 'car-service-tracker.refresh-token';

export async function saveRefreshToken(token: string): Promise<void> {
  await Keychain.setGenericPassword('refresh-token', token, {
    service: SERVICE,
    accessible: Keychain.ACCESSIBLE.AFTER_FIRST_UNLOCK_THIS_DEVICE_ONLY,
  });
}

export async function loadRefreshToken(): Promise<string | null> {
  try {
    const credentials = await Keychain.getGenericPassword({ service: SERVICE });
    return credentials ? credentials.password : null;
  } catch {
    return null;
  }
}

export async function clearRefreshToken(): Promise<void> {
  try {
    await Keychain.resetGenericPassword({ service: SERVICE });
  } catch {
    // nothing stored, nothing to clear
  }
}
