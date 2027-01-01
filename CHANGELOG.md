# Changelog

Notable changes to this project, built from the git history. Each release of the Android app has a tag. Entries describe what the code does, so some differ from the original commit messages.

## Unreleased

### Added

- A pantry, `/api/pantry`: what there is at home, what is running low or ran out, and what expires. What runs out goes to the shopping list, and recording the purchase fills it up again. It is in the copies of a device and of a shared household. Adds the `Pantry` migration.
- "Mantenimiento y vencimientos", from Hoy: what has to be done at home every so many months, and the documents, insurance and warranties that expire, with ideas to start from. `/api/upkeep` shares them in a household. Marking one as done or renewed sets its next date and can record its cost as an expense, only once even if two people do it. Adds the `HomeUpkeep` migration.
- The phone notifications of payments also announce the maintenance and expiry dates, as many days before as each one says.
- The personal expenses of a year for the SRI, in Copiloto: how much was spent in each of the six types that lower the income tax, the limit for the person's dependants, the estimated reduction and what is missing. `lib/sri_expenses.dart` gives each expense its type and remembers the corrections on the device and in its backup. The Excel file has a sheet with the totals and another one with every expense, so `writeSpreadsheet` takes several sheets.
- "Gas" goes to the category of utilities.
- "Ideas de tareas" adds several chores at a time from a list, with minutes and days already filled in. It only offers a child the ones they do not have.
- A daily phone notification with each child's chores that are left and how many wait for approval, from the hour the person chooses. It is planned for the next 14 days, so it stops two weeks after the app was last opened.
- A bank statement can be an Excel file, `.xlsx` or `.xls`, or a web page with that name. `lib/spreadsheet.dart` reads them. The manuals of Banco Pichincha, Banco del Pacífico and Produbanco offer Excel, and none of them CSV.
- A statement that does not say what is an expense and what is income can be imported: everything starts as an expense, and the person can swap all of them or one. In a card, purchases with positive amounts are expenses.
- A row of a statement can be a transfer between two accounts of the household, instead of an expense or an income. The app remembers it for the next time, and proposes it for the payment of a card, both in the statement of the card and in the one of the bank.
- The category of a row goes also to the next rows with the same text. Shops and companies of Ecuador that a bank writes only by their name, such as Primax, Fybeca or CNEL, start with their category, also in the quick entry and in an invoice.
- A credit card can have a payment date, with its reminders and its place in the next 60 days. "Pagar" records the transfer and moves the date to the next month, and so does a payment that comes from a statement. A card is not late for what was bought after its date.
- On an iPhone or iPad, the web app explains how to move to the Home Screen, because their browsers can delete the data of a page that nobody opens for seven days. Every browser is asked to keep it.
- A new account can restore a backup from Hoy.
- The search of a shared household finds the names that the app gives also in English. `GET /api/transactions/search` takes several `text` values and looks for any of them.
- A reminder in Hoy to save a backup, once a month and only when something changed, while the data is only on the device. The card in Familia shows the date of the last one.
- The app in English. It starts in the language of the device, except for whoever already used it, and can be changed in Familia or before signing in. `lib/english.dart` has the English of each text, and a test finds the missing ones.
- The import of bank statements and the free-text entry understand English words too.
- An invoice can be read from a photo in the Android and iOS apps. `packages/text_reader` reads it on the phone, with ML Kit or Vision.
- An SRI invoice can be opened as an XML file, and its date is used.
- Anyone can delete their own account and what it recorded, `POST /api/account/delete`. In a household with more people, the movements stay.
- A backup file of a shared household, `GET /api/export`. An empty household can start from it, or from one saved on a device.
- The Android app says when there is a newer version, and the web app has a card to download it.
- Every movement of the household in one list, with search, filters and their totals, and a CSV file of what it shows. `GET /api/transactions/search` finds them in pages.
- An icon for the app on Android, iPhone and the web: a white house with a heart, on oak. `app_icon/` puts it in the generated folders.
- Direct downloads of the Android app in GitHub Releases. `casmy.apk` is for adults and has no sensitive permissions. `casmy-ninos.apk` adds the lock for a child's device.
- The next 60 days in Copiloto: each known payment and income with the balance after it, and a warning in Hoy when the money does not reach.
- Someone who used the app without a server is told, when it starts using one, that their data is still on the device and how to copy it.
- The app waits for a free server that was asleep and says so, instead of showing an error.
- The API accepts the `postgresql://` address that Neon gives, and has a health check that does not use the database, `GET /health/live`.
- A daily chore can be only for some days of the week, and a child can have other limits on Saturday and Sunday. Adds the `ChoreDaysAndWeekendLimits` migration.
- A summary of each child's last four weeks, `GET /api/children/{id}/weeks`.
- Every tab, form and question can be read with the phone's letters at twice the size, also when signing in and on a child's device, and every button there has a name for screen readers.
- A limit of minutes per day and allowed hours for a child's screen time, `PUT /api/children/{id}/limits`. Adds the `ScreenTimeLimits` migration.
- A fixed key can sign the APK, so a new version installs over the old one. `android_signing/` is added to the generated Android project.
- OpenAPI document at `/openapi/v1.json`, and architecture notes in `docs/architecture.md`.
- Coverage report in the summary of each CI run.
- The owner of a shared household can make someone else the owner, `PUT /api/family/owner`.
- Phone notifications for bills and installments that are due. `android_reminders/` is added to the generated Android project.
- Loans and debts with other people. A loan is an account of type `Préstamo` with that person's name.
- An optional payment date for a loan, `PUT /api/catalogs/accounts/{id}/due-date`. Adds the `LoanDueDate` migration.
- Bills and incomes that repeat every 2, 3, 6 or 12 months.
- A backup file of the data kept on a device, without the password.
- A shopping list for the household. What was bought becomes one expense.
- A bill can be paid with a movement from the bank statement, or with one already recorded.
- Movements from a bank statement, as a CSV file or rows pasted from a spreadsheet. The app marks the ones already recorded.
- Income that repeats every month, such as a salary.
- White and oak for adults, and brighter pastels for a child's screen, both in light and dark mode. Every color is in `lib/theme.dart`.
- Chores that earn screen time: children, approvals, a balance of minutes, a timer, and a limited session for a child's own device.
- The same lock for iPhone and iPad with Apple's Screen Time, not yet tested on a real device. `ios_lock/` is added to the generated iOS project on a Mac.
- An Android lock that closes other apps while a child is not using minutes. `android_lock/` is added to the generated Android project.
- Movements, categories, budgets, bills and goals can be edited. A movement can have a past date.
- The last 12 months, with income, expenses and categories compared with the month before.
- "Hoy" lists payments due within a week and budgets almost used or exceeded.
- The family split says who should pay whom.
- Goals say how much to save each month.
- Recovery codes to set a new password, without email.
- The owner can remove a person, and anyone else can leave. A person with an account can join a household with an invitation.
- Shared households open without a connection, and the movements recorded meanwhile are sent later, once each.
- Data kept on a device can be copied to a new household.
- A CI job that runs the app on an Android emulator.
- MIT license, README, contributing guide and this changelog.
- `.env.example`, and `.env` loading in the API through DotNetEnv.
- Configurable PostgreSQL host port in `docker-compose.yml`.
- Households in the API. Accounts, categories, movements and plans belong to one household, and an invitation lets another person join it.
- API endpoints for recurring bills, installments, savings goals, and for listing and deleting movements.
- EF Core migrations.
- A workflow that runs the API and app tests on each pull request.
- Shared households in the app: when built with `CASH_API_URL`, people sign in to the API and see the same accounts, movements and plans.
- Invitation links that open the app with the invitation filled in.
- API endpoints to edit an account and list recent movements, a health check, and a limit on login and registration attempts.
- A Docker image and a Render blueprint for the API.
- A CI job where two people share a household through the real API.
- The app asks which account pays a bill or installment, and how much to add to a goal.

### Changed

- Familia says why nobody can be invited while the data is only on the device, and that the personal mode becomes the family mode when a person is added.
- The transactions are saved as an Excel file, `.xlsx`, instead of CSV. With the regional settings of Ecuador, Excel uses the comma for decimals and opened the CSV in a single column. The report of a month saves the file too, instead of copying text.
- The balance of a credit card is what is owed. The app asked for its available balance before, and added it to the money to spend. A card that has a positive balance no longer counts as money, until someone writes what is owed.
- An open app only downloads the household again when something may have changed, `GET /api/version`.
- The API starts faster on a small server, compresses its answers, and closes idle database connections after a minute.
- On Render, login attempts are limited per person instead of for everyone together.
- "Hoy" shows the last movements, and deleting one asks first.
- `GET /api/reports/export-csv` exports every movement instead of the last 500, and takes the filters of the search.
- The database adds the totals of `GET /api/reports/months` and `GET /api/dashboard`, instead of sending every movement to the API.
- The app is now called Casmy. Saved data and earlier backup files keep working.
- The Android app has the id `io.github.crisricky7.cash` instead of `com.example.cash_app`. Android installs it next to an earlier one, and a backup file takes the data to it.
- The money available each day also leaves out this month's unpaid installments.
- Dates and system dialogs in the app are in Spanish.
- Changing the password, leaving a household or being removed closes the sessions that were open. Everyone must sign in again after this update.
- The database connection and JWT signing key come from the environment. The API refuses to start without them.

- `Transaction.CategoryId` is optional. Recreate databases created before migrations existed with `docker compose down -v`.
- The API and the app hash passwords with salted PBKDF2. The app replaces stored plain-text passwords when it opens. New passwords need at least 8 characters.
- Invitation endpoints require authentication.
- Invoices use the VAT written in the XML instead of assuming 15%.
- The app code is split into several files.
- Accounts and categories with movements can no longer be deleted in the API.

### Fixed

- The name of a shop in a photo no longer keeps a zero that the phone read in place of an O.
- On a phone, a touch outside a form with the keyboard open closes only the keyboard. It closed the form and lost what was written. The key of the keyboard also goes to the next field and signs in.
- On Android, the Tareas or Familia tab failed after adding someone whose name starts with an emoji.
- The key of the keyboard saves the name of a child, and a touch outside the dialog no longer loses it.
- Without a server, the menu of a child explains why their own device cannot be linked yet.
- The key of the keyboard adds a person in Familia, or creates the invitation.
- Dark mode stays on after closing the app.
- The chart of the last months fits with letters at twice the size, also with twelve of them.
- App totals, budgets, 50/30/20 and family split added up all months. They now use the current month.
- A bill marked as paid in the app stayed paid forever. It is now pending again each month.
- Paying a bill or installment in the app did not record an expense or change the balance.
- Free-text entry read `Sueldo 1,200.50` as 1.20 and `Internet 2 meses 45` as 2.
- Renaming an account in the app unlinked its movements, and two accounts with the same name both changed balance.
- Installments that do not divide evenly now add up to the exact total, and undoing one restores its amount.
- Simultaneous invitations could exceed 7 people in a household.
- Free-text entry picked the first category when it did not know the word. It now looks for the word in the category names first.
- The Android release could not have reached the internet.
- Simultaneous movements in the API could lose one of the balance changes.
- Months in the API start at midnight in Ecuador, not in UTC.
- Account transfers in the API no longer return 500, and they appear on the dashboard as `Transferencia`.
- CSV exports in the API and the app escape commas, double quotes and line breaks.
- The API CSV export labels transfers as `TRANSFERENCIA` and always uses a dot as the decimal separator.

### Removed

- Hard-coded development credentials and their fallbacks.
- Everything simulated: plans and their payment screen, Payphone and RevenueCat endpoints, stories, and invitations that accepted themselves.
- The server endpoint that guessed a category and VAT from an amount.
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
