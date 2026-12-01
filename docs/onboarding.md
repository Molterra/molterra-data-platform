# Onboarding

## Day one

1. Read the [documentation map](README.md) in order.
2. Get access: GitHub repository, Apple developer team (iPhone work), Foundry development project (Foundry work, once available), the shared secret store.
3. Set up your machine.

```sh
# Node 24.12 or later (see .nvmrc) and Docker
docker run -d --name mdp-pg -e POSTGRES_USER=dev -e POSTGRES_PASSWORD=local_ci \
  -e POSTGRES_DB=consumer_test -p 127.0.0.1:55433:5432 postgres:16
export DATABASE_URL=postgres://dev:local_ci@127.0.0.1:55433/consumer_test
npm ci
npm run typecheck
npm run db:migrate
npm test
```

iPhone work also needs macOS, Xcode and XcodeGen; see [ios/README.md](../ios/README.md).

## First change

Pick an issue labelled `good first issue` in your area, branch from `main`, and follow [CONTRIBUTING.md](../CONTRIBUTING.md).

## Rules worth memorising

- Only fields named in accepted consent terms are stored or sent to Foundry.
- Never log receipts, amounts, merchant names, tokens or participant data.
- Migrations are append-only.
- Credentials come from the environment, never from code or the app.
- The iPhone app talks only to the consumer API.
