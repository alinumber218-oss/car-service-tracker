# Architecture

This page describes the target. It is not built yet.

| Service | Owns |
|---|---|
| auth | users, tokens, SMS codes |
| vehicle | vehicles, mileage |
| service-log | service types and logs |
| file | receipt metadata; files live in Ceph (S3) |

- Backend runs on Kubernetes, packaged with Helm.
- Secrets come from Vault. User passwords are stored only as hashes.
- Liquibase manages the database schema.
- Reminder and notification services come later.
