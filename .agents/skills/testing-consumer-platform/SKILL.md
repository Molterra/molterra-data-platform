---
name: testing-consumer-platform
description: Run the molterra-data-platform checks (typecheck, Postgres tests, iOS bundle export) and drive the loopback demo API end to end. Use before pushing any change in this repo.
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

## Demo API (loopback only, port 4319)

`npm run demo:api` seeds one synthetic offer per process; restart it for a fresh offer.
The server rejects requests with `Origin`/`Sec-Fetch-Site` headers or a non-loopback `Host`.

```sh
ID=$(curl -s http://127.0.0.1:4319/demo/current | sed -E 's/.*"offerId":"([^"]+)".*/\1/')
curl -s -X POST -H 'content-type: application/json' -H "if-match: \"$ID\"" \
  -d '{"decision":"accept"}' http://127.0.0.1:4319/demo/current/decision
```

`If-Match` must be the quoted offer ID: unquoted returns `offer_changed`, missing returns
428 `offer_reference_required`. The body must be exactly `{"decision":"accept"|"decline"}`.
