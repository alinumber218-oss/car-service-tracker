import { Pool, types } from 'pg';

// Return DATE columns as plain 'YYYY-MM-DD' strings. By default node-pg turns them
// into Date objects at local midnight, which can shift the day by timezone.
types.setTypeParser(types.builtins.DATE, (value: string) => value);

export const vehiclePool = new Pool({
  connectionString: process.env.VEHICLE_DATABASE_URL,
});

export const serviceLogPool = new Pool({
  connectionString: process.env.SERVICELOG_DATABASE_URL,
});

for (const pool of [vehiclePool, serviceLogPool]) {
  pool.on('error', (err) => {
    // eslint-disable-next-line no-console
    console.error('Unexpected error on idle PostgreSQL client', err);
  });
}
