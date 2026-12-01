---
name: testing-consumer-platform
description: Run the molterra-data-platform checks (typecheck, Postgres tests, iOS bundle export) and drive the participant API end to end. Use before pushing any change in this repo.
---

# Testing the consumer data platform

Node 24.12+ (`source ~/.nvm/nvm.sh` in a fresh shell) and a disposable PostgreSQL 16.

```sh
docker run -d --name mdp-pg -e POSTGRES_USER=dev -e POSTGRES_PASSWORD=local_ci \
  -e POSTGRES_DB=consumer_test -p 127.0.0.1:55433:5432 postgres:16   # or: docker start mdp-pg
export DATABASE_URL=postgres://dev:local_ci@127.0.0.1:55433/consumer_test
npm ci
npm run typecheck
npm run db:migrate
npm test                      # DB tests create and drop private schemas
CI=1 EXPO_NO_TELEMETRY=1 npm exec --workspace apps/mobile -- expo export --platform ios
```

## Participant API (port 4319)

`npm run api` verifies Core sign-ins against `CORE_API_URL` (default `https://api.molterra.co`; `http://127.0.0.1:<port>`
is allowed for a local stand-in that answers `GET /me` with `{"user":{"id":"<uuid>"}}`). Contract: `docs/consumer-api.md`.

```sh
npm run offer:synthetic -- <core-user-uuid>      # same CORE_API_URL as the server
T=$(curl -s -X POST -H "authorization: Bearer $CORE_ACCESS_TOKEN" http://127.0.0.1:4319/v1/session | sed -E 's/.*"token":"([^"]+)".*/\1/')
curl -s -H "authorization: Bearer $T" http://127.0.0.1:4319/v1/offers
curl -s -X POST -H "authorization: Bearer $T" -H 'content-type: application/json' \
  -d '{"decision":"accept","category":"groceries"}' http://127.0.0.1:4319/v1/offers/<offerId>/decision
```

Requests with `Origin`/`Sec-Fetch-Site` get 403. API tests replace Core with an in-process verifier.
