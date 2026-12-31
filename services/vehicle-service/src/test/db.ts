import crypto from 'crypto';
import fs from 'fs';
import path from 'path';
import { Client } from 'pg';

/**
 * Integration tests need a real PostgreSQL server. Point TEST_DATABASE_URL at
 * a user that may create databases, for example
 *   postgresql://app_user:app_password@localhost:5432/postgres
 * Without it the integration suites are skipped. See docs/TESTING.md.
 */
export const integrationEnabled = Boolean(process.env.TEST_DATABASE_URL);

export interface TestDatabase {
  url: string;
  drop: () => Promise<void>;
}

function urlFor(database: string): string {
  const url = new URL(process.env.TEST_DATABASE_URL as string);
  url.pathname = `/${database}`;
  return url.toString();
}

async function withClient<T>(url: string, fn: (client: Client) => Promise<T>): Promise<T> {
  const client = new Client({ connectionString: url });
  await client.connect();
  try {
    return await fn(client);
  } finally {
    await client.end();
  }
}

/** Creates a throw-away database and runs every .sql file in migrationsDir on it. */
export async function createTestDatabase(prefix: string, migrationsDir: string): Promise<TestDatabase> {
  const name = `${prefix}_${crypto.randomBytes(4).toString('hex')}`;
  await withClient(process.env.TEST_DATABASE_URL as string, (c) => c.query(`CREATE DATABASE ${name}`));

  const url = urlFor(name);
  const files = fs.readdirSync(migrationsDir).filter((f) => f.endsWith('.sql')).sort();
  await withClient(url, async (c) => {
    for (const file of files) await c.query(fs.readFileSync(path.join(migrationsDir, file), 'utf-8'));
  });

  return {
    url,
    drop: () =>
      withClient(process.env.TEST_DATABASE_URL as string, (c) =>
        c.query(`DROP DATABASE IF EXISTS ${name} WITH (FORCE)`),
      ).then(() => undefined),
  };
}
