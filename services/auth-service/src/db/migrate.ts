/**
 * Minimal migration runner: executes every .sql file in ./migrations in
 * filename order. Good enough for a small number of services at MVP stage;
 * swap for node-pg-migrate or Prisma Migrate if the schema grows complex.
 */
// Must be first: loads .env before the database pool is created.
import 'dotenv/config';
import fs from 'fs';
import path from 'path';
import { pool } from './pool';

async function migrate() {
  const dir = path.join(__dirname, 'migrations');
  const files = fs.readdirSync(dir).filter((f) => f.endsWith('.sql')).sort();

  for (const file of files) {
    const sql = fs.readFileSync(path.join(dir, file), 'utf-8');
    // eslint-disable-next-line no-console
    console.log(`Running migration: ${file}`);
    await pool.query(sql);
  }

  // eslint-disable-next-line no-console
  console.log('Migrations complete.');
  await pool.end();
}

migrate().catch((err) => {
  // eslint-disable-next-line no-console
  console.error('Migration failed:', err);
  process.exit(1);
});
