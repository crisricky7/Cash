# Architecture notes

How the API and the app are built. The [README](../README.md) has the features, the setup and the limits.

The API describes its endpoints in OpenAPI, at `/openapi/v1.json`. The summaries are in `backend/src/Cash.Api/ApiDocs.cs`, and a test fails when an endpoint has none.

## Layers of the API

| Project | What it holds | Depends on |
|---|---|---|
| `Cash.Domain` | Entities, enums, exceptions, and the repository and unit-of-work interfaces | Nothing |
| `Cash.Application` | Use cases as MediatR commands and queries, the DTOs, and the household's calendar | `Cash.Domain` |
| `Cash.Infrastructure` | EF Core, migrations, repositories, tokens and password hashing | `Cash.Application` |
| `Cash.Api` | Minimal API endpoints, authentication, rate limits and errors | `Cash.Application`, `Cash.Infrastructure` |

An operation that touches several records, such as paying a bill, is a command. Simple changes to one record call `IUnitOfWork` from the endpoint.

## A request, step by step

```mermaid
sequenceDiagram
    participant App
    participant Api as Cash.Api
    participant Handler as Command handler
    participant Db as PostgreSQL
    App->>Api: POST /api/bills/{id}/pay with a token
    Api->>Db: Is the token's session still current?
    Api->>Handler: PayBillCommand
    Handler->>Db: Begin a transaction
    Handler->>Db: Record the expense, lower the balance, mark the month as paid
    Handler->>Db: Commit
    Api-->>App: 200 with the transaction id
```

- **Household scope:** the token carries the household. `CashDbContext` filters every query by it and writes it on every new record, so an endpoint cannot reach another household by mistake.
- **Sessions:** a user has a `SessionVersion`, and so does a child's linked device. A token with an older version is rejected. Changing the password or the household raises it.
- **Children's devices:** their token has a child id and no user id. The default policy asks for a user id, so they only reach `/api/child`.
- **Balances:** they change with `Balance = Balance + amount` in the database, so two movements at once both count. Commands that check something first lock the row or use a unique index.
- **Repeated requests:** the app chooses the id of each movement. Sending it again after a lost answer records nothing new.
- **Errors:** handlers throw the exceptions of `Cash.Domain`, and `ApiExceptionHandler` turns them into problem details with a message in Spanish that the app shows.
- **Months:** they start and end at the household's midnight, `America/Guayaquil` unless `Household__TimeZone` says otherwise. Dates are stored in UTC.

## Data model

Every table belongs to a household. `CashDbContext` filters all of them by it except `Household` and `User`, because login looks for a user before knowing the household.

```mermaid
erDiagram
    Household ||--|{ User : "has members"
    Household ||--o{ HouseholdInvitation : "invites with"
    Household ||--o{ Account : has
    Household ||--o{ Category : has
    Household ||--o{ SavingsGoal : has
    Household ||--o{ ShoppingItem : has
    Household ||--o{ PantryItem : has
    Household ||--o{ UpkeepItem : has
    Household ||--o{ Child : has
    Account ||--o{ Transaction : "source of"
    Account |o--o{ Transaction : "destination of"
    Category |o--o{ Transaction : classifies
    User |o--o{ Transaction : records
    Category ||--o{ RecurringBill : classifies
    RecurringBill ||--o{ BillPayment : "is paid by"
    Transaction ||--o{ BillPayment : pays
    CreditCardInstallment |o--o{ Transaction : "is paid by"
    Child ||--o{ Chore : has
    Chore ||--o{ ChoreCompletion : "is done in"
    Child ||--o{ ScreenTimeEntry : "earns and uses"
```

- A **transaction** is an income, an expense or a transfer. Only a transfer has a destination account, and only the others have a category.
- A **loan** is an account of type `Préstamo` with the other person's name. Its balance is positive when they owe the household. Lending and paying back are transfers, so they are neither expenses nor income.
- A **bill payment** links a month of a bill to the transaction that paid it. Deleting the transaction makes the bill pending again.
- An **upkeep item** is a maintenance or something that expires. It keeps only its next date and the last time it was done. Its cost is a normal transaction, without a link.
- An account or a category with transactions cannot be deleted, so the history is never lost.

## The app

The app has two modes, chosen when it is built. Without `CASH_API_URL`, the data stays on the device. With it, a household shares the data through the API.

- **Screens** only read Riverpod providers and call `HouseholdActions`. They only look at the mode to choose a text or to hide an option that needs the API.
- **`LocalHouseholdActions`** changes the providers and saves them with `CashStorageEngine`, in `shared_preferences`.
- **`SharedHouseholdActions`** calls the API and then loads the household again. Another person's changes arrive every minute, and when the app comes back to the front. It first asks `GET /api/version`, and only loads everything if the answer is new. The API counts every request that can change something, in memory, so it must run as a single process.
- **`ApiClient`** waits for a free server that was asleep. Until it starts, its host answers errors for it, which a browser hides from the app. The app asks `GET /health/live` every second and then repeats the request. A change is only repeated when the server started after the request failed, so it is never made twice.
- **Without a connection**, the shared mode shows the last known data. New movements wait in a queue and are sent once.
- **Texts** are written in Spanish, inside `tr()`, and `english.dart` has the English of each one. What the app stores by itself, such as the name of the first categories, stays in Spanish and `trFilled()` shows it in the chosen language. A search in English sends the server the stored words too.
- **Photos of invoices** are read by the phone. `packages/text_reader` gives the lines and where they are, and `receipt.dart` decides which one is the shop, the date, the VAT and the total. If it finds no total, the field stays empty: it does not guess.
- **Excel files** are read and written by `spreadsheet.dart`, without a plugin. A written date or amount keeps its type, because a CSV depends on the language of each Excel.
- **Bank statements** end as rows of text cells, whatever the file is. `spreadsheet.dart` turns `.xlsx`, `.xls` and HTML tables into them, and `bank_statement.dart` finds the columns by their titles.
- **The types of the SRI** are not stored in the movements. `sri_expenses.dart` works them out each time from what the person chose, the words of the text and the category, in that order. `KnownWords` has the words that say both the category and the type. The choices stay on the device and in the person's backup, and never go to the server, because each person files their own annex.
- **What is owed** is an account with a negative balance: a loan with the name of the person, or a credit card. Paying it is a transfer, so nothing is counted twice as an expense.
- **Release builds** leave out the code that seems unused, so what only exists by its name needs a keep rule, as in `packages/text_reader/android/consumer-rules.pro`. `tool/test_release.sh` runs one on the emulator.
- **Phone notifications** share the 64 that an iPhone keeps: 14 for the chores and the nearest 50 of payments and upkeep together. The range of its number tells the kind of each one.
- **Rules about money**, such as due dates, budgets and who owes whom, are functions without state in `money.dart` and `planning.dart`.
