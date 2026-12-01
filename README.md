# NoSignal Pay

A simulated digital wallet for paying between phones with QR codes. One phone shows a payment
request as a QR code, the other scans it, checks the amount and who is charging, and confirms.

It is a two-person university project. **All money is simulated.** Offline payments (paying with
no signal, which gives the project its name) are planned for later milestones.

<p align="center">
  <img src="docs/screenshots/login.png" alt="Login screen" width="260">
  &nbsp;&nbsp;
  <img src="docs/screenshots/home.png" alt="Home screen with balance and actions" width="260">
</p>

## What it does today

- Register, sign in and sign out. An expired session goes back to sign in.
- Top up with test money: $100, $500 or $1,000, up to $10,000 every 24 hours.
- Charge: enter an amount, show the QR code and see when it is paid. A charge lasts 10 minutes.
- Pay: scan the QR code (or paste it), check the amount and who is charging, and confirm.
- See the balance, the latest movements and the full history.

## How it works

- **App** (`app/`): Flutter, with `provider` for state and `dio` for HTTP.
- **API** (`api/`): FastAPI and SQLAlchemy on PostgreSQL 17, with Alembic migrations.
- **Hosting** (`render.yaml`): optional, runs the API and its database on Render.
- Balances come from a double-entry ledger: every transaction has entries that add up to zero, and
  nothing in the ledger is ever updated or deleted.
- Amounts are integer cents everywhere, never floating point.
- Every request that moves money needs an `Idempotency-Key` header, so retrying a payment never
  charges twice.
- The QR code holds only `NSP:1:REQ:<uuid>`: no amount and no personal data. The phone asks the
  server for the details before paying.

## Running it

You need Docker and Flutter 3.50.

### API

```bash
cp .env.example .env                           # then set JWT_SECRET (see the comments in the file)
docker compose up -d --build                   # PostgreSQL + API on http://localhost:8000
docker compose exec api alembic upgrade head   # create the tables
```

Check it with `curl http://localhost:8000/api/v1/health`. The interactive API docs are at
http://localhost:8000/docs.

### App

```bash
cd app
flutter pub get
flutter run --dart-define=API_BASE_URL=http://localhost:8000          # iPhone simulator
flutter run --dart-define=API_BASE_URL=http://10.0.2.2:8000           # Android emulator
flutter run --dart-define=API_BASE_URL=http://<laptop-ip>:8000        # physical phone
```

A physical phone must be on the same Wi-Fi network as the laptop. Simulators have no camera, so the
scan screen also has a field to paste the code.

## Deploying to Render

`render.yaml` describes the API and its database. In Render choose **New > Blueprint**, pick this
repository and the `develop` branch, and apply it. Render creates the secrets. After that, it
deploys every push to `develop` that passes CI, and migrations run on every start (`api/start.sh`).

Point the app at it (HTTPS, no trailing slash); the phones can be on any network:

```bash
cd app
flutter run --release --dart-define=API_BASE_URL=https://<service>.onrender.com        # connected phone
flutter build apk --release --dart-define=API_BASE_URL=https://<service>.onrender.com  # Android APK to share
```

On the free plan the API sleeps after 15 minutes idle and takes about a minute to wake up, longer
than the app's 10-second timeout: open `/api/v1/health` in a browser first. The free database
expires 30 days after it is created.

## Tests

```bash
docker compose exec api pytest          # API tests, against a real PostgreSQL database
docker compose exec api ruff check .    # lint
cd app && flutter analyze && flutter test
```

CI runs all of these on pull requests and on pushes to `main` and `develop`. It also checks code
formatting on the API and builds the Android debug APK.

## Known limitations

Acceptable for simulated money, but not for a real wallet:

- No limit on sign-in attempts.
- Tokens last 24 hours and cannot be revoked or renewed.
- Offline payments are not implemented yet: both phones need a connection.
- Release builds need the API on HTTPS; plain HTTP works only in debug builds.

## Project layout

```text
api/        FastAPI app (routers, services, models, schemas), Alembic migrations and tests
app/        Flutter app (screens, widgets, providers, ApiClient)
docs/       Screenshots
.github/    CI workflow
render.yaml Hosted API and database on Render
```

## License

[MIT](LICENSE)
