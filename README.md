# Casmy

Track personal and household expenses, budgets, card installments and savings goals.

[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](LICENSE)
[![Build APK & Deploy Flutter Web](https://github.com/crisricky7/Cash/actions/workflows/build-apk.yml/badge.svg)](https://github.com/crisricky7/Cash/actions/workflows/build-apk.yml)
[![.NET 10](https://img.shields.io/badge/.NET-10-512BD4.svg)](https://dotnet.microsoft.com/)
[![Flutter stable](https://img.shields.io/badge/Flutter-stable-02569B.svg)](https://flutter.dev/)

**[Open the web app](https://crisricky7.github.io/Cash/)**

> [!WARNING]
> Until an API is deployed and `CASH_API_URL` is set, the published app keeps everything in your browser. The password is hashed, but the financial data is not encrypted, and clearing the browser data deletes it.

## What is Casmy?

Casmy helps a household run its money, built around Ecuadorian everyday finances: amounts in USD, SRI electronic invoices and local digital wallets. It has a Flutter app and a .NET 10 API backed by PostgreSQL. The interface is in Spanish and English.

The app works in two modes, chosen when it is built:

| Mode | How to get it | Where the data lives |
|---|---|---|
| Shared household | Build with `--dart-define=CASH_API_URL=https://your-api` | In the API. Everyone in the household sees the same accounts, movements and plans from their own phone. |
| Local | Build without `CASH_API_URL` | Only on the device |

Casmy is a personal project under active development. It used to be called Cash, and the repository, the web address and the code still use that name. The visible name is in `mobile/cash_app/lib/app_name.dart`. No API is hosted yet: see [Deployment](#deployment).

## Features

### Flutter app

These features work in both modes:

- Registration and login
- Accounts and wallets, with balances and transfers
- Income and expense categories with monthly budgets
- Free-text entry: `Almuerzo 8.50 deuna` or `Lunch 8.50 deuna` becomes an expense with a detected amount, account and category
- Every movement in one list, with search by text or amount, filters by dates, type, category, account and person, the totals of what it shows, and an Excel file of it
- Invoice entry from a photo in the Android and iOS apps, from an SRI XML file, or by hand. The app finds the shop, the date, the total and the VAT, and the person checks them before saving. The phone itself reads the photo, and the app does not keep it.
- Credit card installments, savings goals and recurring bills. Paying a bill or an installment records the expense and lowers the account balance.
- Monthly totals, budgets and 50/30/20 breakdown for each of the last 12 months, compared with the month before
- Money lent to or borrowed from other people, with partial payments and an optional payment date. It is part of the net worth, but not an expense, an income or money to spend.
- Reminders inside the app for bills, installments, cards and loans due within a week, and for budgets almost used or exceeded
- The next 60 days: each known payment and income, what is left after it, and a warning when the money does not reach
- Phone notifications the day before a bill, installment, card or loan is due and on that day, in the Android and iOS apps, between 9 and 10 in the morning. Each phone turns them on, and they carry no amounts. The maintenance and expiry dates of the home are announced too. Another one, once a day from the hour the person chooses, lists the chores that are left.
- Income that repeats every month, such as a salary. It does not count as available money until it is received.
- Importing a bank statement from an Excel file (`.xlsx` or `.xls`), a CSV or text file, or pasted rows. The columns are recognized by their titles, in Spanish or English, and movements already recorded are left unchecked. When the file does not say what is an expense and what is income, the person can swap them, and any row can be a transfer with another account of the household. A row that looks like a recurring bill can mark it as paid.
- Credit cards. The balance of a card is what is owed, so it is taken off the money to spend and the credit limit is never counted as money. A card can have a payment date each month, with reminders, and paying it is a transfer, because its purchases are already expenses.
- Marking a bill as paid with a movement that is already recorded, without a second expense
- A shopping list for the household. What was bought becomes one expense, and items can be checked without a connection.
- A pantry with what there is at home. Each product is enough, running low or out, and can have an expiry date. What is running low or out goes to the shopping list, and recording the purchase fills it up again. Hoy counts what is missing and what expires within a week.
- Maintenance of the home that repeats, such as cleaning the water tank, and what expires: documents, insurance and warranties. Each one says how many days before it wants to be announced. Marking it as done or renewed moves it to its next date, and its cost can be recorded as an expense.
- Bills that repeat every 1, 2, 3, 6 or 12 months, with how much to set aside each month
- A backup file with everything recorded. The one of a device can be restored there, on another device or in an empty shared household, and the one of a shared household in another empty one. While the data is only on the device, Hoy asks for a new backup about once a month, and a new account can start from one.
- Correcting movements, categories, bills and goals after saving them
- Small-expense ("gastos hormiga") detection
- Household members, an equal expense split and who should pay whom
- Chores for children, once, on the days of the week an adult chooses, or weekly. A list of ideas, with minutes for each one, adds several at a time. An adult approves them, they earn minutes of screen time, and a timer spends them. An adult can set a limit of minutes per day and the hours when they can be used, with other limits for the weekend; the minutes left stay for another day. A weekly summary shows the chores done and the minutes earned and used.
- A child's screen with only their chores and minutes. In a shared household it opens on the child's own device, linked with a code; in local mode an adult hands over the device and needs the password to come back.
- A lock that keeps other apps closed while no minutes are being used, on Android and, still untested on real devices, on iPhone and iPad
- An Excel file (`.xlsx`) of the transactions of a month. Its dates and amounts work in any language of Excel.
- The expenses of a year in the six types that lower the income tax in Ecuador, for the SRI's annex of personal expenses, compared with the limit for the person's dependants. The words and the category of each expense give its type, and a correction is remembered for the ones with the same name. An Excel file has the totals and every expense.
- Dark mode and a responsive layout for mobile and web
- Spanish and English. The app starts in the language of the device, and it can be changed in Familia or before signing in.

- A recovery code to set a new password. Casmy sends no emails, so the code is shown once, when the account is created.
- Deleting your own account, with the password. Everything it recorded goes with it, except in a household with more people, where the movements stay.

In a shared household:

- The owner invites people with a link, can remove them, can create a recovery code for someone who lost theirs, and can make someone else the owner. Anyone else can leave. Their movements stay.
- Movements can be recorded without a connection. The app opens with the last data it saw and sends the movements when the connection returns, each one once.
- Data that was kept on a device can be copied to a new, empty household.

 The app refreshes when it opens, when it comes back to the foreground, every minute, and with the refresh button.

### .NET API

| Area | Endpoints | What they do |
|---|---|---|
| Auth | `POST /api/auth/register`, `/login` and `/reset-password`, `POST /api/account/recovery-code` and `/delete` | Create a household or join one with an invitation, issue JWTs, recover a password with a code, and delete your own account |
| Dashboard | `GET /api/dashboard` | Balance, monthly totals, spending by member, budgets, recent transactions |
| Transactions | `GET` and `POST /api/transactions`, `GET /api/transactions/recent`, `GET /api/transactions/search`, `PUT` and `DELETE /api/transactions/{id}` | List a month or the last 500, find any by text, amount, type, category, account, person and dates, in pages, record a movement, correct it, or delete it. Balances follow |
| Catalogs | `GET /api/catalogs`, `POST`, `PUT` and `DELETE` under `/api/catalogs/accounts`, `POST`, `PUT` and `DELETE` under `/api/catalogs/categories`, `POST /api/catalogs/accounts/transfer` | Manage accounts and categories, and transfer between accounts |
| Planning | `/api/bills`, `/api/installments`, `/api/goals` | Recurring bills, card installments and savings goals. `POST .../pay` records the expense, and `POST /api/bills/{id}/payments` links a recorded one. A bill in an income category is a recurring income. |
| Shopping | `/api/shopping`, `POST /api/shopping/checkout` | The shared list. Checkout records one expense, removes what was bought and fills it up in the pantry. |
| Pantry | `/api/pantry`, `PUT /api/pantry/{id}/level` | What there is at home, how much is left and when it expires |
| Upkeep | `/api/upkeep`, `POST /api/upkeep/{id}/complete` | Maintenance and expiry dates. Completing one sets its next date and can record its cost. |
| Household | `GET /api/family`, `POST` and `DELETE` under `/api/family/invitations` | Members and invitations. Only the owner can invite. |
| Membership | `PUT /api/family/owner`, `DELETE /api/family/members/{id}`, `POST /api/family/members/{id}/recovery-code`, `POST /api/family/join` | Change the owner, remove a person or leave, help someone recover their password, and join with an existing account |
| Chores | `/api/children`, `/api/chores`, `/api/chore-requests` | Children, their chores, approvals, minutes, limits, timer and linked devices |
| Child's device | `POST /api/auth/child`, `/api/child` | Link a device with a code that works once for 15 minutes. Its session only reaches the child's own chores and timer. |
| Copies | `GET /api/export`, `POST /api/import` | Get a copy of everything the household recorded, and put one, or the data of a device, into an empty household |
| Reports | `GET /api/reports/months?count=12`, `GET /api/reports/export-csv` | Income, expenses and spending by category for each month, or export transactions as CSV with the same filters |
| Health | `GET /health`, `GET /health/live`, `GET /api/version` | Tell whether the API responds, with or without its database, and whether there may be something new to load |
| Reference | `GET /openapi/v1.json` | Describes every endpoint in OpenAPI |

### Current limitations

| Area | Status |
|---|---|
| Hosting | There is no public API yet. |
| Connection | Only income, expenses and transfers can be recorded without a connection. Other changes need it. |
| Invoice reading | The web app does not read photos. The reader is tested with a drawn receipt on an emulator and a simulator, not with receipts from real shops, so it can miss a value or misread it. On Android it is [ML Kit](https://developers.google.com/ml-kit/terms), which sends Google metrics about its use, but never the photo or its text. |
| Bank statements | Tested with files that six programs write, not with one from a real bank. A PDF is not read, and an Excel file with a password has to be opened and copied. |
| Expenses for the SRI | An estimate. The VAT, which does not count, is only known for the invoices that say it, so the totals without it are a range. The app does not know which expenses have a valid invoice, and sends nothing to the SRI. `sri_expenses.dart` needs the values of each new year: the basic basket of January and the income that pays no tax. The limit of 2027 still uses the basket of 2026, and the higher one of Galápagos is missing. |
| Pantry | It matches products by name, so "Papa" and "Papas" are two. It does not count units, and the phone does not notify what expires. |
| Invitations | The owner sends the link themselves. Casmy sends no emails. Invitations expire after 7 days and only work for the invited email. |
| Members | Up to 7 people per household. A person with data in their own household cannot join another one. |
| Backup | The app reminds, but someone has to save the file. In a shared household only the owner can restore one, while the household is empty, and the other people and the children's devices join again. A copy with more than 50,000 movements cannot be restored in one. |
| Authentication | Without the recovery code, and without a household owner who can create another, a forgotten password cannot be changed. A token stays valid for 30 days. Login and registration allow 10 attempts per minute per address. |
| Android | CI runs the app on an emulator, also as the release build that people install. It has not been tested on a real phone. It is not in Google Play, so each new version is downloaded and installed by hand. |
| Web app on iPhone and iPad | Their browsers can delete what a page keeps [after seven days of use without opening it](https://webkit.org/blog/10218/full-third-party-cookie-blocking-and-more/). In local mode the app says so, and how to move the data to the Home Screen, where that does not happen. It has not been tried on a real one. |
| Screen time lock on Android | Only in `casmy-ninos.apk`. Tested on an emulator, not on a real phone. An adult turns on the accessibility permission on the child's device. It starts again from the last known end time without a connection, and asks the server whether an adult started or stopped the timer: every 20 seconds while minutes are being used or the lock is on the screen, and otherwise when the screen turns on or a blocked app is opened. Someone determined can get around it, for example with Android's safe mode. |
| Screen time lock on iPhone and iPad | Built and its rules tested, but never seen blocking: that needs a real device with a child's Apple account in Family Sharing. Apple must also approve the [Family Controls](https://developer.apple.com/documentation/familycontrols) distribution permission for the app and for its `.monitor` extension. Turning a timer on or off from another device takes effect when the child opens the app. `ios_lock/install.rb` adds the lock to the generated project, only on a Mac. |
| Accessibility | Tests check the names of the buttons, the contrast and letters at twice the size. Nobody has used it with a real screen reader yet. |
| Languages | Each device has its own. What a person writes is not translated. The names that the app gives, such as the first categories, are stored in Spanish and shown in English. |
| Tests | CI runs the API and app tests on each pull request. Each run has a coverage report in its summary. |

## Screenshots

| Today | Wallets |
|---|---|
| ![Today: available money, balances and quick entry](docs/screenshots/today.png) | ![Wallets: accounts, loans, recurring bills and budgets](docs/screenshots/wallets.png) |

| Copilot | Family |
|---|---|
| ![Copilot: the next 60 days of payments and the month](docs/screenshots/copilot.png) | ![Family: invitations and members](docs/screenshots/family.png) |

| Chores | A child's device |
|---|---|
| ![Chores: what each child has to do and the minutes they have](docs/screenshots/chores.png) | ![A child's device: their minutes and their chores](docs/screenshots/child.png) |

## Architecture

The backend follows Clean Architecture. `Cash.Domain` has no project dependencies, and it defines the entities and the repository and unit-of-work interfaces. `Cash.Application` holds the use cases, and `Cash.Infrastructure` implements those interfaces with EF Core and PostgreSQL.

Reads and writes follow CQRS through MediatR, with one handler per request:

- **Commands:** `LoginCommand`, `RegisterMemberCommand`, `CreateTransactionCommand`
- **Queries:** `GetDashboardQuery`, `GetCatalogsQuery`

Both sides use the same database. The other endpoints, such as account and category management, still call `IUnitOfWork` directly from `Cash.Api`. Moving them behind handlers is planned.

[docs/architecture.md](docs/architecture.md) follows a request step by step and shows the data model.

```mermaid
flowchart TB
    subgraph mobile["mobile/cash_app (Flutter)"]
        ui["Widgets and Riverpod providers"]
        storage["CashStorageEngine"]
        prefs[("shared_preferences")]
        actions["HouseholdActions"]
        client["ApiClient (dio)"]
        ui --> actions
        actions -- "local" --> storage --> prefs
        actions -- "shared" --> client
    end

    subgraph backend["backend/src (.NET 10)"]
        api["Cash.Api<br/>Minimal API endpoints, JWT auth"]
        application["Cash.Application<br/>MediatR commands and queries, DTOs"]
        infrastructure["Cash.Infrastructure<br/>EF Core, repositories, JWT"]
        domain["Cash.Domain<br/>Entities, enums, interfaces"]
        api --> application
        api --> infrastructure
        infrastructure --> application
        application --> domain
    end

    db[("PostgreSQL 17")]
    infrastructure --> db
    client -- "HTTPS" --> api
```

## Tech stack

| Area | Technology |
|---|---|
| Backend | .NET 10, ASP.NET Core Minimal APIs |
| Application | MediatR |
| Data | Entity Framework Core, Npgsql, PostgreSQL 17 |
| Auth | JWT bearer tokens |
| Mobile and web | Flutter (stable channel), Dart 3.2 or later |
| State, storage and network | Riverpod, shared_preferences, dio |
| Local infrastructure | Docker Compose (PostgreSQL only) |
| Hosting | Docker image and Render blueprint for the API |
| CI/CD | GitHub Actions, GitHub Pages |

## Getting started

### Prerequisites

- [.NET 10 SDK](https://dotnet.microsoft.com/download)
- [Docker](https://www.docker.com/) with Compose
- [Flutter](https://docs.flutter.dev/get-started/install) (stable channel)
- JDK 21, only to build the Android APK

### Backend

```bash
git clone https://github.com/crisricky7/Cash.git
cd Cash
cp .env.example .env
```

Edit `.env` and set your own values:

| Variable | Required | Purpose |
|---|---|---|
| `POSTGRES_PASSWORD` | Yes | PostgreSQL password |
| `POSTGRES_USER`, `POSTGRES_DB` | No | PostgreSQL user and database. Default to `postgres` and `cash_db`. |
| `POSTGRES_PORT` | No | PostgreSQL host port. Defaults to `5432`. |
| `ConnectionStrings__DefaultConnection` | Yes | API connection string, or a `postgresql://` address. Must match the values above. |
| `Jwt__Secret` | Yes | JWT signing key of at least 32 bytes. Generate one with `openssl rand -hex 32`. |
| `RateLimit__AuthPerMinute` | No | Login and registration attempts per minute and address. Defaults to `10`. |
| `RateLimit__ClientIpHeader` | No | Header with the caller's address, when the API is behind several proxies. Only use one that a proxy always overwrites. |
| `Household__TimeZone` | No | Time zone that decides when a month starts. Defaults to `America/Guayaquil`. |

Start PostgreSQL, then the API:

```bash
docker compose up -d
dotnet run --project backend/src/Cash.Api
```

Docker Compose only starts PostgreSQL. The API runs on your machine at `http://localhost:5000` and applies its database migrations on start. A database created before migrations existed must be recreated with `docker compose down -v`, which deletes its data. It stops with an error if a required variable is missing.

### Flutter app

The platform folders are not committed, so generate them first. CI uses the same script.

```bash
cd mobile/cash_app
tool/create_platforms.sh
flutter run -d chrome                                                      # Local mode
flutter run -d chrome --dart-define=CASH_API_URL=http://localhost:5000     # Shared household
```

### Tests

```bash
dotnet test backend/tests/Cash.Api.Tests   # Needs Docker: starts a temporary PostgreSQL
cd mobile/cash_app && flutter test

# The screens that only a shared household has. It needs no server
flutter test --dart-define=CASH_API_URL=http://localhost:1 test/shared_screens_test.dart

# Also runs two people sharing a household against a running API
CASH_TEST_API=http://localhost:5000 flutter test

# The whole app on a connected device or emulator
flutter test integration_test --dart-define=CASH_API_URL=http://10.0.2.2:5000
```

## Deployment

The API runs from `backend/Dockerfile` on any host that takes containers. `render.yaml` sets it up on Render's free plan, with the database in Neon's free plan:

1. In [Neon](https://console.neon.tech/signup), create a project in the region **AWS US East (N. Virginia)**. Open **Connect** and copy the connection string.
2. In [Render](https://dashboard.render.com/register), open **New > Blueprint** and connect this repository. It asks for `ConnectionStrings__DefaultConnection`: paste the string there. Render generates `Jwt__Secret`.
3. In GitHub, open **Settings > Secrets and variables > Actions > Variables** and create `CASH_API_URL` with the address that Render gives the API, without a trailing slash.
4. Run the **Build APK & Deploy Flutter Web** workflow. The web app and the APK now use the API.

### Android app

Each version is in [Releases](https://github.com/crisricky7/Cash/releases), and these addresses always download the last one:

| File | For |
|---|---|
| [casmy.apk](https://github.com/crisricky7/Cash/releases/latest/download/casmy.apk) | Adults. It asks for no sensitive permission. |
| [casmy-ninos.apk](https://github.com/crisricky7/Cash/releases/latest/download/casmy-ninos.apk) | A child's device. It adds the lock, which needs the accessibility permission. Play Protect [can block](https://developers.google.com/android/play-protect/warning-dev-guidance) an app with that permission when it is installed from a browser. |

Both have the id `io.github.crisricky7.cash` and the same signature, so one installs over the other and keeps its data. APKs from before the first release had the id `com.example.cash_app`: Android keeps that app as a separate one, and a backup file takes its data to the new one.

These APKs do not update on their own. When the app opens, and once a day, it asks GitHub for the number of the last release and offers the download if it is newer. It sends nothing about the household.

### Sign the Android app

Android only installs a new version over the old one when both have the same signature. Without a fixed key, every APK has a different one, and uninstalling the old version deletes the data kept on the phone.

1. Create the key in a folder outside the repository. It needs OpenSSL, which comes with Git for Windows:

   ```bash
   mobile/cash_app/tool/create_signing_key.sh ~/casmy-key
   ```

2. In GitHub, open **Settings > Secrets and variables > Actions > Secrets** and create `ANDROID_KEYSTORE_BASE64` with the text in `keystore-base64.txt`, and `ANDROID_KEYSTORE_PASSWORD` with the text in `password.txt`.
3. Keep a copy of the folder somewhere safe and private. Nobody can recover the key from GitHub.

With both secrets, each change in `main` publishes a release. Without them, the key never leaves your computer and publishing takes two steps:

1. Run the workflow by hand. It leaves a draft release with the unsigned APKs.
2. Sign and publish them with `mobile/cash_app/tool/sign_release.sh ~/casmy-key TAG`, where `TAG` is the one of the draft.

Either way, nothing is published if the signature is not the one in `android_signing/certificate.sha256`. Change that file if you create your own key.

### Limits of the free plan

The API creates its tables on the first start. On the free plans:

- Render stops the API after 15 minutes without use, and the next visit waits about a minute. The app says so while it waits.
- Render and Neon each include 5 GB of traffic a month. An open app asks every minute whether something changed, and only then downloads the data again.
- Neon keeps only a few hours of history to go back to, so save a copy from the Familia tab now and then.
- Neon stops the database after 5 minutes without use and gives it about 400 hours a month. Render checks `/health/live`, which does not use the database, so it can stop.
- Render only builds the API again when `backend/` changes, because it includes 500 build minutes a month.

## Project structure

```text
Cash/
├── .github/workflows/
│   ├── build-apk.yml          # Builds the APK and deploys the web app to Pages
│   └── tests.yml              # Runs the API and app tests
├── backend/Dockerfile         # API image
├── backend/src/
│   ├── Cash.Api/              # Minimal API endpoints, startup, configuration
│   ├── Cash.Application/      # MediatR commands and queries, DTOs
│   ├── Cash.Domain/           # Entities, enums, repository interfaces
│   └── Cash.Infrastructure/   # EF Core, repositories, JWT
├── backend/tests/
│   └── Cash.Api.Tests/        # API tests against a temporary PostgreSQL
├── docs/                      # Architecture notes and README screenshots
├── specs/                     # Feature and bug specifications
├── mobile/cash_app/
│   ├── lib/
│   │   ├── main.dart          # Starts the app
│   │   ├── auth_screen.dart, home_shell.dart  # Login, and the tabs with the sync
│   │   ├── today_view.dart, wallets_view.dart, copilot_view.dart, family_view.dart  # One file per tab
│   │   ├── movement_form.dart, invoice_view.dart, payments.dart  # Recording and paying
│   │   ├── common_widgets.dart
│   │   ├── language.dart, language_view.dart, english.dart  # The chosen language, and the English of each text
│   │   ├── household_actions.dart  # What a person can do, local or shared
│   │   ├── api_client.dart    # HTTP client and build configuration
│   │   ├── offline.dart       # Last known data and movements waiting to be sent
│   │   ├── account_dialogs.dart  # Recovery codes, members and data import
│   │   ├── reminders.dart     # Phone notifications for due payments, the home and chores
│   │   ├── forecast.dart      # The next 60 days of payments and the money left
│   │   ├── loans.dart         # Money lent and borrowed
│   │   ├── backup.dart        # Backup files, of a device or a shared household
│   │   ├── money.dart         # Amounts, movements, free text and SRI invoices
│   │   ├── receipt.dart       # What a photo of an invoice says
│   │   ├── planning.dart      # Months, due payments, budgets and who owes whom
│   │   ├── month_report.dart, household_cards.dart  # Months, reminders and split
│   │   ├── sri_expenses.dart, sri_expenses_view.dart  # Personal expenses for the SRI
│   │   ├── shopping.dart, shopping_view.dart  # Shopping list
│   │   ├── upkeep.dart, upkeep_view.dart  # Maintenance and expiry dates
│   │   ├── models.dart, providers.dart, storage.dart
│   ├── test/                  # Flutter tests
│   ├── integration_test/      # A full session, adding a child, the notifications and the photo reader, on a device. All but the first also in a release build
│   ├── packages/text_reader/  # Reads the text of a photo with ML Kit on Android and Vision on iOS
│   ├── app_icon/, android_lock/, android_reminders/, android_signing/, ios_lock/  # What tool/create_platforms.sh adds to the generated folders
│   ├── tool/                  # Platform folders, APKs and Android test scripts
│   ├── web_offline/           # Service worker that opens the web app without a connection
│   └── pubspec.yaml
├── .env.example               # Environment variable template
├── docker-compose.yml         # Local PostgreSQL
├── render.yaml                # Render blueprint for the API
├── CHANGELOG.md
├── CONTRIBUTING.md
└── LICENSE
```

## Roadmap

Unchecked items are planned.

### Near-term

- [x] [#2](https://github.com/crisricky7/Cash/issues/2) Add backend tests and coverage, and run them in CI
- [x] [#3](https://github.com/crisricky7/Cash/issues/3) Add Flutter tests for `SmartInputParser` and `CashStorageEngine`
- [x] [#4](https://github.com/crisricky7/Cash/issues/4) Harden authentication in the API and the app
- [x] [#5](https://github.com/crisricky7/Cash/issues/5) Scope API data per user or household
- [x] [#6](https://github.com/crisricky7/Cash/issues/6) Fix account transfers and CSV escaping
- [x] [#7](https://github.com/crisricky7/Cash/issues/7) Split `main.dart` into feature modules
- [x] [#8](https://github.com/crisricky7/Cash/issues/8) Document the API with OpenAPI and add architecture notes

### Mid-term

- [x] Password recovery, and removing a person from a household
- [x] Connect the Flutter app to the API
- [x] Add EF Core migrations, and persist installments, goals and recurring bills
- [x] Offline support: a local cache and movements that sync with the API
- [x] Internationalization in English and Spanish
- [x] Accessibility: screen reader labels, contrast and text scaling
- [x] Performance: paginated transaction lists and database-side aggregation

### Ideas

- [x] Read invoices from photos with OCR
- [x] Reminders for recurring bills and installment due dates

## Contributing

See [CONTRIBUTING.md](CONTRIBUTING.md).

## License

Released under the [MIT License](LICENSE). Copyright (c) 2026 Ricardo Muñoz.
