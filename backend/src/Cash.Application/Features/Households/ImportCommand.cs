using Cash.Application.Features.Transactions;
using Cash.Domain;
using Cash.Domain.Entities;
using Cash.Domain.Enums;
using Cash.Domain.Interfaces;
using MediatR;

namespace Cash.Application.Features.Households;

public record ImportedAccount(string? Name, string? Type, decimal Balance, DateOnly? DueDate = null);
public record ImportedCategory(string? Name, TransactionType Type, decimal MonthlyBudget, string? Bucket503020);
public record ImportedMovement(string? Description, decimal Amount, TransactionType Type, string? Category, string? Account, string? DestinationAccount, string? MemberName, DateTimeOffset Date, string? BillId, string? InstallmentId);
public record ImportedBill(string Id, string? Name, string? Category, decimal Amount, int DueDay, int EveryMonths = 1, int DueMonth = 1);
public record ImportedInstallment(string Id, string? CardName, string? Description, decimal TotalAmount, int TotalInstallments, int PaidInstallments, decimal PaidAmount, int CutOffDay, int DueDay);
public record ImportedChore(string Id, string? Title, int Minutes, ChoreRepeat Repeat, DateTimeOffset CreatedAt, int Days = Chore.EveryDay);
public record ImportedCompletion(string ChoreId, string? Title, int Minutes, DateOnly Period, ChoreStatus Status, DateTimeOffset CreatedAt);
public record ImportedScreenTime(int Minutes, string? Description, DateTimeOffset Date);
public record ImportedChild(string? Name, DateTimeOffset? TimerStartedAt, IReadOnlyList<ImportedChore> Chores, IReadOnlyList<ImportedCompletion> Completions, IReadOnlyList<ImportedScreenTime> History,
    int? DailyLimitMinutes = null, int? AllowedFromMinute = null, int? AllowedToMinute = null, DateOnly? UsageDay = null, int UsageDayMinutes = 0,
    Chores.DayLimits? Weekend = null);
public record ImportedShoppingItem(string? Name, string? Quantity, decimal? Price, bool IsChecked, DateTimeOffset CreatedAt, DateTimeOffset? BoughtAt, string? AddedBy = null);
public record ImportedPantryItem(string? Name, PantryLevel Level = PantryLevel.Enough, DateOnly? ExpiresOn = null);
public record ImportedUpkeep(string? Title, UpkeepKind Kind, DateOnly? DueDate, int EveryMonths = 0, int NoticeDays = 0, string? Note = null, DateOnly? LastDoneOn = null);
public record ImportedGoal(string? Title, decimal TargetAmount, decimal CurrentAmount, DateTimeOffset TargetDate);

/// <summary>
/// Copies the data that the app kept on one device, or a copy of another household, into an empty household. It is all
/// or nothing, and a second try fails because the household is no longer empty, so nothing is duplicated.
/// </summary>
public record ImportCommand(
    IReadOnlyList<ImportedAccount> Accounts, IReadOnlyList<ImportedCategory> Categories, IReadOnlyList<ImportedMovement> Movements,
    IReadOnlyList<ImportedBill> Bills, IReadOnlyList<ImportedInstallment> Installments, IReadOnlyList<ImportedGoal> Goals,
    IReadOnlyList<ImportedChild>? Children = null, IReadOnlyList<ImportedShoppingItem>? Shopping = null,
    IReadOnlyList<ImportedPantryItem>? Pantry = null,
    IReadOnlyList<ImportedUpkeep>? Upkeep = null) : IRequest;

public class ImportCommandHandler(IUnitOfWork unitOfWork, ICurrentUser currentUser, HouseholdCalendar calendar) : IRequestHandler<ImportCommand>
{
    private const int MaxItems = 50_000;

    public Task Handle(ImportCommand request, CancellationToken ct) => unitOfWork.InTransactionAsync(async () =>
    {
        if (request is not { Accounts: not null, Categories: not null, Movements: not null, Bills: not null, Installments: not null, Goals: not null })
            throw new InvalidRequestException("Faltan datos para completar la copia.");
        if (request.Movements.Count > MaxItems) throw new InvalidRequestException($"Se pueden pasar hasta {MaxItems} movimientos.");
        var household = await unitOfWork.Households.LockAsync(currentUser.HouseholdId ?? Guid.Empty, ct) ?? throw new KeyNotFoundException("El hogar no existe.");
        if (household.OwnerId != currentUser.UserId) throw new ForbiddenException("Solo quien es titular del hogar puede pasar datos a él.");
        if (await HouseholdContents.HasDataAsync(unitOfWork, ct)) throw new ConflictException("Tu hogar ya tiene datos. Solo se pueden pasar a un hogar vacío.");

        var accounts = await ReplaceAccountsAsync(request, household.Id, ct);
        var categories = await ReplaceCategoriesAsync(request, household.Id, ct);

        var bills = new Dictionary<string, RecurringBill>();
        foreach (var b in request.Bills)
        {
            var bill = new RecurringBill { Name = Text(b.Name, "Pago fijo"), CategoryId = categories[Key(b.Category)].Id, Amount = Amount(b.Amount), DueDayOfMonth = Day(b.DueDay), EveryMonths = RecurringBill.Frequencies.Contains(b.EveryMonths) ? b.EveryMonths : 1, DueMonth = Math.Clamp(b.DueMonth, 1, 12) };
            bills[b.Id] = bill;
            await unitOfWork.Bills.AddAsync(bill, ct);
        }
        var installments = new Dictionary<string, CreditCardInstallment>();
        foreach (var i in request.Installments)
        {
            var total = Amount(i.TotalAmount);
            var paid = Round(i.PaidAmount);
            if (i.TotalInstallments is < 1 or > 120 || i.PaidInstallments < 0 || i.PaidInstallments > i.TotalInstallments || paid < 0 || paid > total)
                throw new InvalidRequestException($"El diferido {i.Description} no es válido.");
            var item = new CreditCardInstallment
            {
                CardName = Text(i.CardName, "Tarjeta"), Description = Text(i.Description, "Diferido"), TotalAmount = total, PaidAmount = paid,
                TotalInstallments = i.TotalInstallments, PaidInstallments = i.PaidInstallments, CutOffDay = Day(i.CutOffDay), DueDay = Day(i.DueDay)
            };
            installments[i.Id] = item;
            await unitOfWork.Installments.AddAsync(item, ct);
        }
        foreach (var g in request.Goals)
            await unitOfWork.Goals.AddAsync(new SavingsGoal { Title = Text(g.Title, "Meta"), TargetAmount = Amount(g.TargetAmount), CurrentAmount = Math.Max(0, Round(g.CurrentAmount)), TargetDate = g.TargetDate.UtcDateTime }, ct);

        // Balances already include these movements, so they are stored without adjusting them.
        var paidMonths = new HashSet<(Guid, int, int)>();
        foreach (var m in request.Movements)
        {
            var transfer = m.Type == TransactionType.Transfer;
            var movement = new Transaction
            {
                AccountId = accounts[Key(m.Account)].Id,
                DestinationAccountId = transfer && !string.IsNullOrWhiteSpace(m.DestinationAccount) ? accounts[Key(m.DestinationAccount)].Id : null,
                CategoryId = transfer ? null : categories[Key(m.Category)].Id,
                InstallmentId = m.InstallmentId is not null && installments.TryGetValue(m.InstallmentId, out var installment) ? installment.Id : null,
                UserId = currentUser.UserId,
                MemberName = Text(m.MemberName, currentUser.FullName),
                Amount = Amount(m.Amount),
                Type = m.Type,
                Description = Text(m.Description, "Movimiento"),
                Date = m.Date.UtcDateTime
            };
            await unitOfWork.Transactions.AddAsync(movement, ct);

            if (m.BillId is null || !bills.TryGetValue(m.BillId, out var bill)) continue;
            var day = calendar.ToLocal(movement.Date);
            if (paidMonths.Add((bill.Id, day.Year, day.Month)))
                await unitOfWork.BillPayments.AddAsync(new BillPayment { RecurringBillId = bill.Id, Year = day.Year, Month = day.Month, TransactionId = movement.Id }, ct);
        }
        // As with the accounts, their order is the one of the copy.
        var createdAt = DateTime.UtcNow;
        foreach (var c in request.Children ?? []) await AddChildAsync(c, createdAt = createdAt.AddMilliseconds(1), ct);
        foreach (var i in request.Shopping ?? [])
            await unitOfWork.Shopping.AddAsync(new ShoppingItem
            {
                Name = Text(i.Name, "Producto"), Quantity = i.Quantity?.Trim() ?? "", Price = i.Price is > 0 ? Round(i.Price.Value) : null,
                AddedBy = Text(i.AddedBy, currentUser.FullName), IsChecked = i.IsChecked, CreatedAt = i.CreatedAt.UtcDateTime, BoughtAt = i.BoughtAt?.UtcDateTime
            }, ct);
        foreach (var i in request.Pantry ?? [])
            await unitOfWork.Pantry.AddAsync(new PantryItem { Name = Text(i.Name, "Producto"), Level = Enum.IsDefined(i.Level) ? i.Level : PantryLevel.Enough, ExpiresOn = i.ExpiresOn }, ct);
        foreach (var i in request.Upkeep ?? [])
            await unitOfWork.Upkeep.AddAsync(new UpkeepItem
            {
                Title = Text(i.Title, "Mantenimiento"), Kind = i.Kind == UpkeepKind.Expiry ? UpkeepKind.Expiry : UpkeepKind.Maintenance, DueDate = i.DueDate,
                EveryMonths = Math.Clamp(i.EveryMonths, 0, UpkeepItem.MaxMonths), NoticeDays = Math.Clamp(i.NoticeDays, 0, UpkeepItem.MaxNoticeDays),
                Note = i.Note?.Trim() ?? "", LastDoneOn = i.LastDoneOn, CreatedAt = createdAt = createdAt.AddMilliseconds(1)
            }, ct);
        await unitOfWork.SaveChangesAsync(ct);
        return true;
    }, ct);

    private async Task AddChildAsync(ImportedChild imported, DateTime createdAt, CancellationToken ct)
    {
        if (imported is not { Chores: not null, Completions: not null, History: not null }) throw new InvalidRequestException("Faltan datos para completar la copia.");
        var child = new Child
        {
            Name = Text(imported.Name, "Hijo/a"), BalanceMinutes = imported.History.Sum(h => h.Minutes), TimerStartedAt = imported.TimerStartedAt?.UtcDateTime,
            UsageDay = imported.UsageDay, UsageDayMinutes = Math.Max(0, imported.UsageDayMinutes), CreatedAt = createdAt
        };
        Chores.ScreenTime.SetLimits(child, new(imported.DailyLimitMinutes, imported.AllowedFromMinute, imported.AllowedToMinute), imported.Weekend);
        if (child.BalanceMinutes < 0) throw new InvalidRequestException($"Los minutos de {child.Name} no son válidos.");
        await unitOfWork.Children.AddAsync(child, ct);
        var chores = new Dictionary<string, Chore>();
        foreach (var c in imported.Chores)
        {
            var chore = new Chore { ChildId = child.Id, Title = Text(c.Title, "Tarea"), Minutes = ChoreMinutes(c.Minutes), Repeat = c.Repeat, Days = c.Days is >= 1 and <= Chore.EveryDay ? c.Days : Chore.EveryDay, CreatedAt = c.CreatedAt.UtcDateTime };
            chores[c.Id] = chore;
            await unitOfWork.Chores.AddAsync(chore, ct);
        }
        foreach (var c in imported.Completions)
            if (chores.TryGetValue(c.ChoreId, out var chore))
                await unitOfWork.ChoreCompletions.AddAsync(new ChoreCompletion
                {
                    ChildId = child.Id, ChoreId = chore.Id, Title = Text(c.Title, chore.Title), Minutes = ChoreMinutes(c.Minutes), Period = c.Period, Status = c.Status, CreatedAt = c.CreatedAt.UtcDateTime
                }, ct);
        foreach (var h in imported.History)
            await unitOfWork.ScreenTime.AddAsync(new ScreenTimeEntry { ChildId = child.Id, Minutes = h.Minutes, Description = Text(h.Description, "Minutos"), Date = h.Date.UtcDateTime }, ct);
    }

    private static int ChoreMinutes(int minutes) => minutes is >= 1 and <= Chores.ScreenTime.MaxChoreMinutes
        ? minutes : throw new InvalidRequestException("Los minutos de una tarea no son válidos.");

    private async Task<Dictionary<string, Account>> ReplaceAccountsAsync(ImportCommand request, Guid householdId, CancellationToken ct)
    {
        var result = new Dictionary<string, Account>();
        foreach (var a in request.Accounts)
        {
            // Older versions of the app allowed two accounts with the same name, and movements only know the name.
            if (result.TryGetValue(Key(a.Name), out var same)) same.Balance += Round(a.Balance);
            else result[Key(a.Name)] = new Account { Name = Text(a.Name, "Cuenta"), AccountType = Text(a.Type, "Banco"), Balance = Round(a.Balance), DueDate = a.DueDate };
        }
        // An account deleted on the device can still have movements.
        foreach (var name in request.Movements.SelectMany(m => new[] { m.Account, m.Type == TransactionType.Transfer ? m.DestinationAccount ?? m.Account : m.Account }))
            result.TryAdd(Key(name), new Account { Name = Text(name, "Cuenta") });

        var startingNames = HouseholdDefaults.Accounts(householdId).Select(a => Key(a.Name)).ToHashSet();
        foreach (var existing in await unitOfWork.Accounts.GetAllAsync(ct))
            if (startingNames.Contains(Key(existing.Name)) || result.ContainsKey(Key(existing.Name))) unitOfWork.Accounts.Delete(existing);
        // The app lists them in the order they were created.
        var createdAt = DateTime.UtcNow;
        foreach (var account in result.Values)
        {
            account.CreatedAt = createdAt = createdAt.AddMilliseconds(1);
            await unitOfWork.Accounts.AddAsync(account, ct);
        }
        return result;
    }

    private async Task<Dictionary<string, Category>> ReplaceCategoriesAsync(ImportCommand request, Guid householdId, CancellationToken ct)
    {
        var result = new Dictionary<string, Category>();
        foreach (var c in request.Categories)
            result.TryAdd(Key(c.Name), new Category
            {
                Name = Text(c.Name, "General"),
                Type = c.Type == TransactionType.Income ? TransactionType.Income : TransactionType.Expense,
                MonthlyBudget = Math.Max(0, Round(c.MonthlyBudget)),
                Bucket503020 = Text(c.Bucket503020, "Necesidades (50%)")
            });
        foreach (var m in request.Movements.Where(m => m.Type != TransactionType.Transfer))
            result.TryAdd(Key(m.Category), new Category { Name = Text(m.Category, "General"), Type = m.Type });
        foreach (var b in request.Bills)
            result.TryAdd(Key(b.Category), new Category { Name = Text(b.Category, "General"), Type = TransactionType.Expense });

        var startingNames = HouseholdDefaults.Categories(householdId).Select(c => Key(c.Name)).ToHashSet();
        foreach (var existing in await unitOfWork.Categories.GetAllAsync(ct))
            if (startingNames.Contains(Key(existing.Name)) || result.ContainsKey(Key(existing.Name))) unitOfWork.Categories.Delete(existing);
        foreach (var category in result.Values) await unitOfWork.Categories.AddAsync(category, ct);
        return result;
    }

    private static string Key(string? name) => (name ?? "").Trim().ToLowerInvariant();
    private static string Text(string? value, string fallback) => string.IsNullOrWhiteSpace(value) ? fallback : value.Trim();
    private static decimal Round(decimal value) => Math.Round(value, 2, MidpointRounding.AwayFromZero);
    private static int Day(int day) => Math.Clamp(day, 1, 31);

    private static decimal Amount(decimal value)
    {
        var amount = Round(value);
        Ledger.RequireValidAmount(amount);
        return amount;
    }
}
