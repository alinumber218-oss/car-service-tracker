# Testing

The backend services (`auth-service`, `vehicle-service`, `service-log-service`) use Jest, ts-jest and
supertest.

## Two kinds of tests

| Kind | Files | Needs |
|---|---|---|
| Unit | `*.test.ts` | nothing |
| Integration | `*.integration.test.ts` | PostgreSQL (`TEST_DATABASE_URL`) |

Integration tests build the real Express app (`createApp()`), run the real SQL
migrations in a throwaway database (random name, dropped afterwards) and call
the HTTP endpoints. RabbitMQ is replaced by a mock, so it is not needed.

Without `TEST_DATABASE_URL` the integration suites are **skipped**, not failed,
and Jest prints them as skipped. A green run without the database therefore
proves less; use `scripts/test.sh` before pushing.

## Running

    ./scripts/test.sh            # starts a disposable Postgres container, runs everything
    ./scripts/test.sh --unit     # no database
    TEST_DATABASE_URL=postgresql://user:pw@localhost:5432/postgres ./scripts/test.sh

The user in `TEST_DATABASE_URL` needs the `CREATEDB` privilege.
Single service: `npm test --workspace=vehicle-service`.
Coverage: `npm test --workspace=vehicle-service -- --coverage`.

## What is covered

- **vehicle-service**: request validation (UUIDs, mileage limits), mileage rules
  (409 on lower reading, row locking), unknown ids (404 instead of a crash), the ownership
  check, error handler (malformed JSON, oversized body, 500).
- **service-log-service**: request validation (UUIDs, dates, cost limits), service-log
  creation, RabbitMQ publisher (outage tolerated, reconnect with back-off), and what happens
  when vehicle-service is down (503, nothing saved) or rejects the token (502).
- **The ownership contract** (`libs/shared-types/src/ownership.ts`): vehicle-service is tested
  against the real database and must answer every case of `VEHICLE_OWNERSHIP_CONTRACT`;
  service-log-service's client is tested against a stub that answers the same cases. Change the
  contract and both test suites must follow.
- **auth-service**: register/login/refresh/me, duplicate email (409), token
  checks, error handler.

## Rules for new code

1. Every route handler is wrapped in `asyncHandler`; Express 4 does not catch
   rejected promises and the process would crash.
2. A bug fix gets a test that fails without the fix.
3. Keep `src/test/db.ts` as the only place that creates test databases.

## CI

The pipeline test jobs get a PostgreSQL service and `TEST_DATABASE_URL`; this
is wired up in the runner step.
