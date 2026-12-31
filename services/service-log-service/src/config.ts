const REQUIRED = ['SERVICELOG_DATABASE_URL', 'JWT_ACCESS_SECRET', 'VEHICLE_SERVICE_URL'];

/** Stops the service at start-up, with a clear message, if configuration is missing. */
export function assertConfig(): void {
  const missing = REQUIRED.filter((name) => !process.env[name]);
  if (missing.length > 0) {
    throw new Error(`Missing required environment variables: ${missing.join(', ')}`);
  }
}
