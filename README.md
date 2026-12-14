# Ojas: quick-commerce, end to end

Ojas is a quick-delivery app for a **farsan** shop (fafda, khaman, sev, jalebi and friends), built as a learning project. It works like a 10-minute grocery app: customers order from the nearest store, staff pack the order, a rider picks it up and delivers it, and an admin runs the business.
The name, the logo (`branding/ojas-logo.svg`, a citrus slice that doubles as the "O"), the colours and the UI are all original.

| Part | Tech | Folder |
|---|---|---|
| API | ASP.NET Core (.NET 10), EF Core 10, PostgreSQL, SignalR, JWT | `backend/` |
| Web console (store staff + admin) | Angular 21 (standalone components, signals) | `web/` |
| Mobile app (all four roles) | Flutter | `mobile/` |
| Database | PostgreSQL 15+ (locally), Neon free tier (hosted) | |
| Hosting | Render free plan (`render.yaml`) | |

## Contents

1. [Run it locally](#run-it-locally)
2. [Demo accounts and the main flows](#demo-accounts-and-the-main-flows)
3. [How roles work](#how-roles-work)
4. [Architecture](#architecture)
5. [Deploy free: Render + Neon](#deploy-free-render--neon)
6. [Taking it towards production](#taking-it-towards-production)
7. [Project map](#project-map)

---

## Run it locally

**You need:** [.NET 10 SDK](https://dotnet.microsoft.com/download), [Node.js 20.19+ or 22](https://nodejs.org), [PostgreSQL 15+](https://www.postgresql.org/download/windows/) (only its programs are used), and [Flutter](https://docs.flutter.dev/get-started/install) for the mobile app.

The commands below are for PowerShell, run from the repo folder.

### Everything at once

```powershell
.\scripts\dev.ps1
```

This does three things:
- Starts a private PostgreSQL on port **5433**, with its data in `.devdb/`. A PostgreSQL you already run on 5432 is not touched.
- Opens the **API** in its own window at http://localhost:5116. Interactive API docs are at http://localhost:5116/docs.
- Opens the **web console** in its own window at http://localhost:4200.

The first API start creates the tables and loads demo data: 2 stores in Ahmedabad, 8 farsan categories, about 55 products and 5 users.

Then start the mobile app:

```powershell
cd mobile; flutter pub get; flutter run -d chrome
```

On an Android emulator, use `flutter run` instead. It reaches the API at `10.0.2.2:5116` automatically.
**On a real Android phone (APK):**

1. Find your PC's Wi-Fi IP with `ipconfig`, for example `192.168.0.104`.
2. Start the API so the network can reach it:

   ```powershell
   dotnet run --project backend/src/Ojas.Api --launch-profile lan
   ```

   If Windows Firewall asks about `dotnet`, allow **Private networks**.
3. Build the APK:

   ```powershell
   cd mobile; flutter build apk --release --dart-define=API_BASE_URL=http://192.168.0.104:5116
   ```

4. Copy `mobile/build/app/outputs/flutter-apk/app-release.apk` to the phone and install it. You may need to allow installs from unknown sources.
5. Keep the phone on the same Wi-Fi as the PC.

The APK allows plain `http://` so it can reach your PC. Builds pointed at the HTTPS Render URL don't need that.

### Step by step (what `dev.ps1` does)

```powershell
.\scripts\dev-db.ps1
```

```powershell
dotnet run --project backend/src/Ojas.Api --launch-profile http
```

```powershell
cd web; npm install; npm start
```

Other database commands:
- `.\scripts\dev-db.ps1 -Stop` stops the database.
- `.\scripts\dev-db.ps1 -Reset` wipes it. The next API start seeds it again.

### Check it works

```powershell
.\scripts\smoke-test.ps1
```

This drives a whole day's business through the API, with the API running:
- Role checks
- A cash order going through store, rider and delivery code
- An online test payment, then a refund on cancel
- Stock edits
- The admin dashboard

It ends with `All checks passed.`

Unit tests:

```powershell
dotnet test backend/Ojas.slnx
```

```powershell
cd mobile; flutter test
```

## Demo accounts and the main flows

You log in with a phone number and a one-time code. Locally no SMS is sent: the code is always **123456**, and the login screens fill it in for you.

| Phone | Name | Roles | Where |
|---|---|---|---|
| 9000000004 | Chitra | Customer | Home address in Navrangpura, Ahmedabad |
| 9000000002 | Sanjay | Store staff | Ojas Navrangpura |
| 9000000003 | Ravi | Rider | Ojas Navrangpura |
| 9000000001 | Asha | Admin + Customer | all stores |
| 9000000005 | Meera | Customer + Rider | Ojas Satellite |

Any other number signs up as a new customer.

**One order, start to finish:**

1. **Customer** (mobile app, Chitra). The home screen finds the nearest open store and shows the delivery ETA.
   - Browse, search, add to the cart, pick a slot and pay with cash or **Pay online**.
   - Pay online opens a test gateway: tap *Simulate successful payment*.
   - The tracking screen shows the **4-digit delivery code**.
2. **Store staff** (web console at :4200, or the app, Sanjay). The order appears on the order desk instantly, with a sound.
   - Accept → Start packing → Packed.
   - Stock is reserved when the order is placed, and given back if the order is cancelled or rejected.
3. **Rider** (mobile app, Ravi). Go online, see the order under *Available*, and accept it.
   - Once it is packed: *Picked up* → *Start ride* (simulated GPS; the customer sees the rider move).
   - Enter the customer's code → *Delivered*. A cash order is marked paid at that moment.
4. **Admin** (web console, Asha).
   - Live dashboard: orders, revenue, active pipeline, riders online, low stock.
   - Search all orders.
   - Manage products, categories and stores.
   - **Assign roles** to any user.

The customer's tracking screen follows every step live.

## How roles work

- One account can hold **several roles**: `Customer`, `Rider`, `StoreStaff`, `Admin`. They are stored in `user_roles`.
- Riders and store staff also have an **assigned store**.
- New sign-ups get `Customer`. Only an admin can grant or remove roles, in **Users & roles** in the web console or in the app's admin screens. An admin cannot remove their own Admin role.
- The roles go into the JWT (`role` claims). Every API endpoint declares who may call it, for example `[Authorize(Roles = "StoreStaff,Admin")]`.
- Data access is checked as well. For example:
  - Staff only see their own store's queue.
  - Riders with an assigned store only see that store's orders.
  - The delivery code is shown only to the customer and admins.
- **Mobile app:** after login, the app opens the screens for the user's main role. Users with more than one role get a **role switcher** (top right, or Account → Your roles).
- **Web console:** shows only the menu items the user's roles allow. Customer-only and rider-only users are sent to the mobile app.
- After an admin changes someone's roles, that person gets them on their next token refresh (at most 30 minutes), or straight away via *Check for new roles*.

## Architecture

```
 Flutter app (customer / rider / staff / admin) ┐          ┌──────────────────────────────┐
                                                ├─ HTTPS ──▶  ASP.NET Core API (one service)│──▶ PostgreSQL
 Angular console (staff / admin)                ┘  + WSS   │  REST /api · SignalR /hubs  │    (Neon)
                                                           └──────────────────────────────┘
```

The API is a **modular monolith**: one deployable, split by feature under `backend/src/Ojas.Api/Features/`.

| Module | What it does |
|---|---|
| `Auth` | OTP login (SMS is mocked), short-lived JWT access token (30 min) plus a rotating refresh token (30 days, stored hashed), `/api/me` |
| `Catalog` | categories, products, nearest-store lookup (distance + delivery radius), admin CRUD |
| `Inventory` | stock per store. Changes are atomic SQL updates, and a check constraint keeps stock ≥ 0 |
| `Customers` | addresses, server-side cart (validated against the store's stock) |
| `Orders` | placing orders (one transaction: reserve stock → snapshot prices and address → clear cart), the order state machine, store/rider/admin endpoints, a background job that expires unpaid orders after 15 minutes |
| `Payments` | Razorpay-style flow with a **mock gateway**: create order → checkout → verify HMAC signature. No real keys anywhere |
| `Admin` | users and roles, dashboard |
| `Realtime` | SignalR hub with groups per user, store, rider pool and order. Pushes order updates and rider location |

**Order states**

```
PendingPayment ─▶ Placed ─▶ Accepted ─▶ Packing ─▶ ReadyForPickup ─▶ OutForDelivery ─▶ Delivered
      │              │          │          │             │
      └──────────────┴──────────┴──────────┴─────────────┴──▶ Cancelled / Rejected (stock returned, payment refunded)
```

- A rider can claim an order from *Accepted* onwards, so they can ride to the store while it is packed.
- Customers can cancel until the store accepts. Admins can cancel until pickup.
- Every change is written to `order_status_events`, which is the timeline the customer sees.
- Two people acting on the same order at once is handled with PostgreSQL's `xmin` row version. The loser gets a `409 Conflict`.

**Fees:** free delivery from ₹199, otherwise ₹25, plus a ₹4 handling fee. **ETA:** 4 minutes to pack + 2.5 minutes per km. Both are in `Features/Orders/OrderModels.cs` and `Features/Catalog`.

**Errors and limits:**
- Every error is an RFC 7807 `ProblemDetails` with a machine-readable `code`.
- Lists are paged with `?page=&pageSize=` (max 100).
- OTP endpoints are rate-limited to 10 per minute per IP.
- Health check: `/health`.

**Database:**
- Changes go through EF Core migrations in `backend/src/Ojas.Api/Data/Migrations`.
- To add one: `dotnet ef migrations add <Name> -p backend/src/Ojas.Api -o Data/Migrations`.
- Tables and columns use snake_case.

## Deploy free: Render + Neon

Total cost is ₹0. You need a GitHub account, a [Render](https://render.com) account and a [Neon](https://neon.tech) account.

### 1. Database on Neon

1. Create a Neon project, for example `ojas`, in a region near your Render region (Singapore suits India).
2. In **Connection details**, copy the connection string. It looks like `postgresql://user:pass@ep-xxx.ap-southeast-1.aws.neon.tech/neondb?sslmode=require`.
3. **Pooled or direct?**
   - Neon shows two hosts: the normal one and one ending in `-pooler`, which goes through PgBouncer.
   - **Use the direct host (no `-pooler`)**, because the API runs migrations on startup, and migrations and PgBouncer don't mix well.
   - The API already keeps a small pool (10 connections), which fits the free tier.
   - If you later run many API instances, switch the app to the `-pooler` host and run migrations separately (see below). The code detects `-pooler` and sets `No Reset On Close`.
4. Neon's free compute **suspends after 5 minutes idle**. The first query after that takes a second or two.
   - The API allows for this: 30-second connect timeout and automatic retries (`EnableRetryOnFailure`).

### 2. Push the repo to GitHub

```powershell
git remote add origin https://github.com/<you>/ojas.git
```

```powershell
git push -u origin main
```

### 3. API and web console on Render

1. In Render: **New → Blueprint**, then pick your repo. Render reads `render.yaml` and proposes two services:
   - **ojas-api**: Docker web service on the free plan. It builds `backend/Dockerfile`; there is no pre-deploy step because the API migrates itself on boot.
   - **ojas-web**: static site. It builds the Angular console with `API_URL` baked into `config.js`, and has an SPA rewrite.
2. When asked for **DATABASE_URL**, paste the Neon connection string. `Jwt__Secret` and `Payments__KeySecret` are generated by Render.
3. After the first deploy, check the real service URLs. If your names differ from `ojas-api` / `ojas-web`:
   - Set `API_URL` on **ojas-web** to the API's URL, then redeploy it.
   - Set `Cors__Origins` on **ojas-api** to the web URL.
4. Open `https://<api>.onrender.com/health`. It should say `Healthy`. Then open the console URL and log in as 9000000001 / 123456.
5. Point the mobile app at the API:

   ```powershell
   cd mobile; flutter build apk --dart-define=API_BASE_URL=https://ojas-api.onrender.com
   ```

All environment variables are listed in `backend/.env.example`. Never commit real values.

### Free-plan things to know

- **Cold starts.** A free Render web service sleeps after 15 minutes without traffic. The next request wakes it in about 30–60 seconds, plus a moment for Neon to wake.
  - The mobile app waits up to 70 seconds, so the first login is just slow.
  - To demo smoothly, open `/health` a minute before.
  - Paid plans don't sleep.
- **SignalR on the free plan:** WebSockets work. A sleeping instance drops connections, and the clients reconnect automatically.
- **Demo login is on.** `render.yaml` sets `Otp__DevFixedCode=123456` and `Otp__ExposeInResponse=true`, so anyone can log in as any seeded user, **including the admin**.
  - That is fine for a private demo.
  - Before real users arrive, remove both variables, plug in a real SMS provider (implement `ISmsSender`), and change or delete the demo admin.
- The free Neon plan has about 0.5 GB of storage, which is plenty here.

## Taking it towards production

What is already production-minded:
- Migrations
- Transactions and atomic stock updates
- Optimistic concurrency
- Hashed and rotated refresh tokens
- RBAC on every endpoint
- Validation and ProblemDetails
- Paging
- Rate-limited OTP
- Health checks
- Forwarded headers behind a proxy
- Config entirely from the environment

What to add as it grows, roughly in this order:

1. **Real integrations.**
   - An SMS provider behind `ISmsSender`.
   - Razorpay live mode behind `IPaymentGateway`: replace `MockRazorpayGateway`, verify signatures, and add the **payment webhook** so a closed browser doesn't lose a payment.
   - Push notifications (FCM) for riders and customers when the app is in the background.
2. **Run migrations outside the app.**
   - Set `Database__MigrateOnStartup=false` and `Database__Seed=false`.
   - Run `dotnet ef database update` (or an idempotent script from `dotnet ef migrations script --idempotent`) from CI against the direct Neon host.
   - Then point the app at the pooled host.
3. **Redis.**
   - Cache the catalogue and the nearest store per geohash.
   - Use it as the **SignalR backplane** (`AddStackExchangeRedis`) so you can run more than one API instance.
   - Move rate limiting there so limits hold across instances.
4. **A queue and an outbox.**
   - Write domain events (`OrderPlaced`, `OrderDelivered`…) to an outbox table in the same transaction.
   - Publish them to a queue (RabbitMQ, Azure Service Bus, SQS).
   - Notifications, invoices, analytics and rider assignment consume them instead of running inside the request.
5. **A separate rider-location service.** GPS pings are high-volume and short-lived.
   - Send them to a small service that keeps the latest position in Redis (GEO commands) and fans out over WebSockets.
   - Keep only sampled points in PostgreSQL.
6. **Better geo.**
   - PostGIS with polygon delivery zones instead of a radius.
   - Real road ETA from a routing engine.
   - Automatic rider assignment (nearest idle rider, batching).
7. **Ops.**
   - Structured logs and OpenTelemetry traces.
   - Error tracking.
   - Integration tests against a throwaway Postgres (Testcontainers).
   - Backups and point-in-time restore, which are built into Neon's paid plans.

## Project map

```
backend/
  Dockerfile, .env.example
  src/Ojas.Api/
    Program.cs              wiring: DB, auth, CORS, rate limits, SignalR, ProblemDetails, migrate + seed
    Common/                 errors, paging, phone and DATABASE_URL helpers, geo
    Data/                   entities, DbContext, seed data, migrations
    Features/               Auth, Catalog, Inventory, Customers, Orders, Payments, Admin
    Realtime/               SignalR hub + notifier
  tests/Ojas.Api.Tests/    unit tests (state machine, fees, helpers)
web/                        Angular console. src/app/{core,layout,pages,shared}; public/config.js holds the API URL
mobile/                     Flutter app. lib/{core,ui,features/{auth,customer,rider,store,admin,shared}}
scripts/                    dev.ps1, dev-db.ps1, smoke-test.ps1
render.yaml                 Render blueprint (API + console)
branding/                   logo
```

**Note on Flutter:** the app was built and tested with Flutter 3.13 (Dart 3.1) and also works on newer versions.
Running `flutter upgrade` is recommended. After upgrading, `flutter analyze` may suggest small lint changes, such as `CardThemeData` instead of `CardTheme`.
