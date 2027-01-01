using System.Data;
using System.Linq.Expressions;
using Cash.Domain;
using Cash.Domain.Entities;
using Cash.Domain.Enums;
using Cash.Domain.Interfaces;
using Cash.Infrastructure.Persistence;
using Microsoft.EntityFrameworkCore;
using Npgsql;

namespace Cash.Infrastructure.Repositories;

public class Repository<T>(CashDbContext context) : IRepository<T> where T : class
{
    protected readonly CashDbContext _context = context;
    public async Task<T?> GetByIdAsync(Guid id, CancellationToken ct = default) => await _context.Set<T>().FirstOrDefaultAsync(e => EF.Property<Guid>(e, "Id") == id, ct);
    public async Task<IReadOnlyList<T>> GetAllAsync(CancellationToken ct = default) => await _context.Set<T>().AsNoTracking().ToListAsync(ct);
    public async Task<IReadOnlyList<T>> FindAsync(Expression<Func<T, bool>> predicate, CancellationToken ct = default) => await _context.Set<T>().AsNoTracking().Where(predicate).ToListAsync(ct);
    public Task<bool> AnyAsync(Expression<Func<T, bool>> predicate, CancellationToken ct = default) => _context.Set<T>().AnyAsync(predicate, ct);
    public async Task AddAsync(T entity, CancellationToken ct = default) => await _context.Set<T>().AddAsync(entity, ct);
    public void Update(T entity) => _context.Set<T>().Update(entity);
    public void Delete(T entity) => _context.Set<T>().Remove(entity);
}

public class AccountRepository(CashDbContext context) : Repository<Account>(context), IAccountRepository
{
    public async Task<decimal> AdjustBalanceAsync(Guid id, decimal delta, CancellationToken ct = default)
    {
        await _context.Accounts.Where(a => a.Id == id).ExecuteUpdateAsync(s => s.SetProperty(a => a.Balance, a => a.Balance + delta), ct);
        return await _context.Accounts.Where(a => a.Id == id).Select(a => a.Balance).SingleAsync(ct);
    }

    public async Task<bool> UpdateDetailsAsync(Guid id, string name, string accountType, decimal? balance, CancellationToken ct = default) =>
        await _context.Accounts.Where(a => a.Id == id).ExecuteUpdateAsync(s => s
            .SetProperty(a => a.Name, name)
            .SetProperty(a => a.AccountType, accountType)
            .SetProperty(a => a.Balance, a => balance ?? a.Balance), ct) == 1;
}

public class TransactionRepository(CashDbContext context) : Repository<Transaction>(context), ITransactionRepository
{
    private IQueryable<Transaction> WithDetails => _context.Transactions.AsNoTracking()
        .Include(t => t.Account).Include(t => t.DestinationAccount).Include(t => t.Category).OrderByDescending(t => t.Date);

    public Task<Transaction?> LockAsync(Guid id, CancellationToken ct = default) =>
        _context.Transactions.FromSql($"SELECT * FROM \"Transactions\" WHERE \"Id\" = {id} FOR UPDATE").FirstOrDefaultAsync(ct);

    public async Task<IReadOnlyList<Transaction>> GetRecentWithDetailsAsync(int count, CancellationToken ct = default) =>
        await WithDetails.Take(count).ToListAsync(ct);

    public async Task<IReadOnlyList<Transaction>> GetBetweenAsync(DateTime fromUtc, DateTime toUtc, CancellationToken ct = default) =>
        await WithDetails.Where(t => t.Date >= fromUtc && t.Date < toUtc).ToListAsync(ct);

    public async Task<IReadOnlyList<Transaction>> SearchAsync(TransactionFilter filter, TransactionCursor? after, int count, CancellationToken ct = default)
    {
        var found = Matching(filter);
        // The id decides between movements of the same moment, so that no page repeats or skips one.
        if (after is not null)
            found = found.Where(t => EF.Functions.LessThan(ValueTuple.Create(t.Date, t.Id), ValueTuple.Create(after.Date, after.Id)));
        return await Newest(found).Take(count).ToListAsync(ct);
    }

    public IAsyncEnumerable<Transaction> StreamAsync(TransactionFilter filter) => Newest(Matching(filter)).AsAsyncEnumerable();

    public async Task<IReadOnlyList<TransactionTotal>> GetTotalsAsync(TransactionFilter filter, CancellationToken ct = default) =>
        await Matching(filter).GroupBy(t => new { t.Type, t.CategoryId, t.MemberName })
            .Select(g => new TransactionTotal(g.Key.Type, g.Key.CategoryId, g.Key.MemberName, g.Count(), g.Sum(t => t.Amount)))
            .ToListAsync(ct);

    public async Task<IReadOnlyList<MonthTotal>> GetMonthTotalsAsync(DateTime fromUtc, DateTime toUtc, string timeZoneId, decimal smallAmount, CancellationToken ct = default) =>
        await _context.Transactions.Where(t => t.Date >= fromUtc && t.Date < toUtc && t.Type != TransactionType.Transfer)
            .Select(t => new { Day = TimeZoneInfo.ConvertTimeBySystemTimeZoneId(t.Date, timeZoneId), t.Type, t.CategoryId, t.Amount })
            .GroupBy(t => new { t.Day.Year, t.Day.Month, t.Type, t.CategoryId })
            .Select(g => new MonthTotal(g.Key.Year, g.Key.Month, g.Key.Type, g.Key.CategoryId, g.Sum(t => t.Amount),
                g.Count(t => t.Amount <= smallAmount), g.Sum(t => t.Amount <= smallAmount ? t.Amount : 0)))
            .ToListAsync(ct);

    private static IQueryable<Transaction> Newest(IQueryable<Transaction> query) => query.AsNoTracking()
        .Include(t => t.Account).Include(t => t.DestinationAccount).Include(t => t.Category)
        .OrderByDescending(t => t.Date).ThenByDescending(t => t.Id);

    private IQueryable<Transaction> Matching(TransactionFilter filter)
    {
        var query = _context.Transactions.AsQueryable();
        if (filter.FromUtc is { } from) query = query.Where(t => t.Date >= from);
        if (filter.ToUtc is { } to) query = query.Where(t => t.Date < to);
        if (filter.Type is { } type) query = query.Where(t => t.Type == type);
        if (filter.AccountId is { } account) query = query.Where(t => t.AccountId == account || t.DestinationAccountId == account);
        if (filter.CategoryId is { } category) query = query.Where(t => t.CategoryId == category);
        if (filter.MemberName is { } member) query = query.Where(t => t.MemberName == member);
        if (filter.Texts is { Count: > 0 })
        {
            var texts = filter.Texts.Select(PlainText.Of).ToArray();
            query = query.Where(t => t.Amount == filter.Amount || texts.Any(text =>
                PlainText.Sql(t.Description).Contains(text)
                || PlainText.Sql(t.Category!.Name).Contains(text)
                || PlainText.Sql(t.Account!.Name).Contains(text)
                || PlainText.Sql(t.DestinationAccount!.Name).Contains(text)));
        }
        else if (filter.Amount is { } amount) query = query.Where(t => t.Amount == amount);
        return query;
    }
}

public class InstallmentRepository(CashDbContext context) : Repository<CreditCardInstallment>(context), IInstallmentRepository
{
    public async Task<bool> TryChangePaidAsync(Guid id, int expectedPaid, int delta, decimal amountDelta, CancellationToken ct = default) =>
        await _context.Installments.Where(i => i.Id == id && i.PaidInstallments == expectedPaid)
            .ExecuteUpdateAsync(s => s.SetProperty(i => i.PaidInstallments, i => i.PaidInstallments + delta).SetProperty(i => i.PaidAmount, i => i.PaidAmount + amountDelta), ct) == 1;
}

public class SavingsGoalRepository(CashDbContext context) : Repository<SavingsGoal>(context), ISavingsGoalRepository
{
    public async Task<bool> AddContributionAsync(Guid id, decimal amount, CancellationToken ct = default) =>
        await _context.Goals.Where(g => g.Id == id)
            .ExecuteUpdateAsync(s => s.SetProperty(g => g.CurrentAmount, g => g.CurrentAmount + amount), ct) == 1;
}

public class HouseholdRepository(CashDbContext context) : Repository<Household>(context), IHouseholdRepository
{
    public Task<Household?> LockAsync(Guid id, CancellationToken ct = default) =>
        _context.Households.FromSql($"SELECT * FROM \"Households\" WHERE \"Id\" = {id} FOR UPDATE").AsNoTracking().FirstOrDefaultAsync(ct);
}

public class ChildRepository(CashDbContext context) : Repository<Child>(context), IChildRepository
{
    public Task<Child?> LockAsync(Guid id, CancellationToken ct = default) =>
        _context.Children.FromSql($"SELECT * FROM \"Children\" WHERE \"Id\" = {id} FOR UPDATE").FirstOrDefaultAsync(ct);

    public Task<Child?> LockByLinkCodeAsync(string codeHash, CancellationToken ct = default) =>
        _context.Children.FromSql($"SELECT * FROM \"Children\" WHERE \"LinkCodeHash\" = {codeHash} FOR UPDATE").IgnoreQueryFilters().FirstOrDefaultAsync(ct);
}

public class ShoppingRepository(CashDbContext context) : Repository<ShoppingItem>(context), IShoppingRepository
{
    public async Task<bool> SetCheckedAsync(Guid id, bool isChecked, CancellationToken ct = default) =>
        await _context.ShoppingItems.Where(i => i.Id == id && i.BoughtAt == null).ExecuteUpdateAsync(s => s.SetProperty(i => i.IsChecked, isChecked), ct) == 1;

    public Task<int> MarkBoughtAsync(IReadOnlyCollection<Guid> ids, DateTime boughtAtUtc, CancellationToken ct = default) =>
        _context.ShoppingItems.Where(i => ids.Contains(i.Id) && i.BoughtAt == null).ExecuteUpdateAsync(s => s.SetProperty(i => i.BoughtAt, boughtAtUtc), ct);
}

public class PantryRepository(CashDbContext context) : Repository<PantryItem>(context), IPantryRepository
{
    public Task<PantryItem?> FindByNameAsync(string name, CancellationToken ct = default)
    {
        var text = PlainText.Of(name);
        return _context.PantryItems.AsNoTracking().FirstOrDefaultAsync(i => PlainText.Sql(i.Name) == text, ct);
    }

    public async Task RestockAsync(IReadOnlyCollection<Guid> shoppingItemIds, CancellationToken ct = default)
    {
        var names = await _context.ShoppingItems.Where(i => shoppingItemIds.Contains(i.Id)).Select(i => i.Name).ToListAsync(ct);
        var texts = names.Select(PlainText.Of).ToArray();
        foreach (var item in await _context.PantryItems.Where(i => texts.Contains(PlainText.Sql(i.Name))).ToListAsync(ct))
            item.SetLevel(PantryLevel.Enough);
        await _context.SaveChangesAsync(ct);
    }
}

public class UpkeepRepository(CashDbContext context) : Repository<UpkeepItem>(context), IUpkeepRepository
{
    public Task<UpkeepItem?> LockAsync(Guid id, CancellationToken ct = default) =>
        _context.UpkeepItems.FromSql($"SELECT * FROM \"UpkeepItems\" WHERE \"Id\" = {id} FOR UPDATE").FirstOrDefaultAsync(ct);
}

public class InvitationRepository(CashDbContext context) : Repository<HouseholdInvitation>(context), IInvitationRepository
{
    public Task<HouseholdInvitation?> GetByTokenAsync(string token, CancellationToken ct = default) =>
        _context.Invitations.IgnoreQueryFilters().FirstOrDefaultAsync(i => i.InvitationToken == token, ct);

    public Task DeleteUsedAsync(string email, CancellationToken ct = default) =>
        _context.Invitations.IgnoreQueryFilters().Where(i => i.InvitedEmail == email && i.Status != "Pending").ExecuteDeleteAsync(ct);
}

public class UnitOfWork(CashDbContext context) : IUnitOfWork
{
    public IAccountRepository Accounts { get; } = new AccountRepository(context);
    public IRepository<Category> Categories { get; } = new Repository<Category>(context);
    public IRepository<User> Users { get; } = new Repository<User>(context);
    public IHouseholdRepository Households { get; } = new HouseholdRepository(context);
    public ITransactionRepository Transactions { get; } = new TransactionRepository(context);
    public IRepository<RecurringBill> Bills { get; } = new Repository<RecurringBill>(context);
    public IRepository<BillPayment> BillPayments { get; } = new Repository<BillPayment>(context);
    public IInstallmentRepository Installments { get; } = new InstallmentRepository(context);
    public ISavingsGoalRepository Goals { get; } = new SavingsGoalRepository(context);
    public IInvitationRepository Invitations { get; } = new InvitationRepository(context);
    public IChildRepository Children { get; } = new ChildRepository(context);
    public IRepository<Chore> Chores { get; } = new Repository<Chore>(context);
    public IRepository<ChoreCompletion> ChoreCompletions { get; } = new Repository<ChoreCompletion>(context);
    public IRepository<ScreenTimeEntry> ScreenTime { get; } = new Repository<ScreenTimeEntry>(context);
    public IShoppingRepository Shopping { get; } = new ShoppingRepository(context);
    public IPantryRepository Pantry { get; } = new PantryRepository(context);
    public IUpkeepRepository Upkeep { get; } = new UpkeepRepository(context);

    public async Task<int> SaveChangesAsync(CancellationToken ct = default)
    {
        try
        {
            return await context.SaveChangesAsync(ct);
        }
        catch (DbUpdateException ex) when (ex.InnerException is PostgresException
            { SqlState: PostgresErrorCodes.UniqueViolation or PostgresErrorCodes.ForeignKeyViolation or PostgresErrorCodes.RestrictViolation })
        {
            throw new ConflictException("El dato ya existe o está en uso.");
        }
        catch (DbUpdateConcurrencyException)
        {
            throw new ConflictException("Otra persona cambió este dato. Vuelve a intentarlo.");
        }
    }

    public async Task<T> InTransactionAsync<T>(Func<Task<T>> work, CancellationToken ct = default)
    {
        await using var transaction = await context.Database.BeginTransactionAsync(ct);
        var result = await work();
        await transaction.CommitAsync(ct);
        return result;
    }

    public async Task<T> SnapshotAsync<T>(Func<Task<T>> read, CancellationToken ct = default)
    {
        await using var transaction = await context.Database.BeginTransactionAsync(IsolationLevel.RepeatableRead, ct);
        return await read();
    }

    public void Dispose() => context.Dispose();
}
