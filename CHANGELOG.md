# Changelog

Notable changes to this project, built from the git history. The project has no tagged releases yet. Entries describe what the code does, so some differ from the original commit messages.

## Unreleased

### Added

- MIT license, README, contributing guide and this changelog.
- `.env.example`, and `.env` loading in the API through DotNetEnv.
- Configurable PostgreSQL host port in `docker-compose.yml`.
- Households in the API. Accounts, categories, movements and plans belong to one household, and an invitation lets another person join it.
- API endpoints for recurring bills, installments, savings goals, and for listing and deleting movements.
- EF Core migrations.
- A workflow that runs the API and app tests on each pull request.
- The app asks which account pays a bill or installment, and how much to add to a goal.

### Changed

- The database connection and JWT signing key come from the environment. The API refuses to start without them.

- `Transaction.CategoryId` is optional. Recreate databases created before migrations existed with `docker compose down -v`.
- The API and the app hash passwords with salted PBKDF2. The app replaces stored plain-text passwords when it opens. New passwords need at least 8 characters.
- Billing and invitation endpoints require authentication, and simulated payments only work in development.
- Accounts and categories with movements can no longer be deleted in the API.

### Fixed

- App totals, budgets, 50/30/20 and family split added up all months. They now use the current month.
- A bill marked as paid in the app stayed paid forever. It is now pending again each month.
- Paying a bill or installment in the app did not record an expense or change the balance.
- Free-text entry read `Sueldo 1,200.50` as 1.20 and `Internet 2 meses 45` as 2.
- Renaming an account in the app unlinked its movements, and two accounts with the same name both changed balance.
- Simultaneous movements in the API could lose one of the balance changes.
- Months in the API start at midnight in Ecuador, not in UTC.
- Account transfers in the API no longer return 500, and they appear on the dashboard as `Transferencia`.
- CSV exports in the API and the app escape commas, double quotes and line breaks.
- The API CSV export labels transfers as `TRANSFERENCIA` and always uses a dot as the decimal separator.

### Removed

- Hard-coded development credentials and their fallbacks.
- Seeded users, and shared sample accounts in the API.
- Simulated fingerprint login, and the option to register as administrator.

## 2026-10-14

### Added

- Annual billing options for the Personal, Family and Family Plus plans in the plan selection screen. No payment is taken in the app.
- `HouseholdInvitation` and `StoryTip` domain entities, with API endpoints for invitations and stories that keep their data in memory.
- Local registration and login in the app, with a separate on-device workspace per email address that starts with empty balances.
- A four-tab layout for the app's views.

### Fixed

- Keyboard overlap in modals, and responsive padding and dropdowns across views.
- Build errors from an undefined variable and an invalid icon name.

## 2026-10-13

### Added

- Initial commit.
- .NET 10 backend with Clean Architecture layers, MediatR, JWT authentication and PostgreSQL.
- Flutter app, plus a GitHub Actions workflow that builds an Android APK.
- Flutter web build, deployed to GitHub Pages by the same workflow.
- Analytics, CSV export, savings goals, recurring bills, dark mode and a plan selection screen.
- Payphone and RevenueCat billing endpoints and a `Subscription` entity. Without a Payphone token, confirmation is simulated.
- Digital wallet accounts, account-to-wallet transfers and API endpoints for accounts and categories.
- Invoice entry from pasted SRI XML with a 15% VAT breakdown, the 50/30/20 view, family expense split and credit card installments.
