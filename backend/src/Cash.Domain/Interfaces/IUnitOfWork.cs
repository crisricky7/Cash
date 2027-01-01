using System.Linq.Expressions;
using Cash.Domain.Entities;
using Cash.Domain.Enums;

namespace Cash.Domain.Interfaces;

public interface IRepository<T> where T : class
{
    Task<T?> GetByIdAsync(Guid id, CancellationToken cancellationToken = default);
    Task<IReadOnlyList<T>> GetAllAsync(CancellationToken cancellationToken = default);
    Task<IReadOnlyList<T>> FindAsync(Expression<Func<T, bool>> predicate, CancellationToken cancellationToken = default);
    Task<bool> AnyAsync(Expression<Func<T, bool>> predicate, CancellationToken cancellationToken = default);
    Task AddAsync(T entity, CancellationToken cancellationToken = default);
    void Update(T entity);
    void Delete(T entity);
}

public interface IAccountRepository : IRepository<Account>
{
    /// <summary>Changes the balance in the database, so simultaneous movements are not lost. Returns the new balance.</summary>
    Task<decimal> AdjustBalanceAsync(Guid id, decimal delta, CancellationToken cancellationToken = default);

    /// <summary>Changes the name and type, and the balance only when given. Returns false if the account does not exist.</summary>
    Task<bool> UpdateDetailsAsync(Guid id, string name, string accountType, decimal? balance, CancellationToken cancellationToken = default);
}

public interface ITransactionRepository : IRepository<Transaction>
{
    /// <summary>Loads a movement and blocks other changes to it until the transaction ends.</summary>
    Task<Transaction?> LockAsync(Guid id, CancellationToken cancellationToken = default);
    Task<IReadOnlyList<Transaction>> GetRecentWithDetailsAsync(int count, CancellationToken cancellationToken = default);
    Task<IReadOnlyList<Transaction>> GetBetweenAsync(DateTime fromUtc, DateTime toUtc, CancellationToken cancellationToken = default);

    /// <summary>The newest movements that match, or the ones that follow <paramref name="after"/>.</summary>
    Task<IReadOnlyList<Transaction>> SearchAsync(TransactionFilter filter, TransactionCursor? after, int count, CancellationToken cancellationToken = default);

    /// <summary>Every movement that matches, newest first, without holding them all in memory.</summary>
    IAsyncEnumerable<Transaction> StreamAsync(TransactionFilter filter);

    /// <summary>Totals by type, category and person of the movements that match. The database adds them.</summary>
    Task<IReadOnlyList<TransactionTotal>> GetTotalsAsync(TransactionFilter filter, CancellationToken cancellationToken = default);

    /// <summary>Income and expenses by month, type and category. Months are the ones of <paramref name="timeZoneId"/>.</summary>
    Task<IReadOnlyList<MonthTotal>> GetMonthTotalsAsync(DateTime fromUtc, DateTime toUtc, string timeZoneId, decimal smallAmount, CancellationToken cancellationToken = default);
}

/// <summary>Which movements to look for. A null value does not filter.</summary>
/// <param name="Texts">Any of them in the description, the category or an account, without looking at capitals or accents.</param>
/// <param name="Amount">With <paramref name="Texts"/>, a movement matches with either one.</param>
/// <param name="AccountId">The account of the movement, or the one that receives a transfer.</param>
public record TransactionFilter(DateTime? FromUtc = null, DateTime? ToUtc = null, IReadOnlyCollection<string>? Texts = null, decimal? Amount = null,
    TransactionType? Type = null, Guid? AccountId = null, Guid? CategoryId = null, string? MemberName = null);

/// <summary>The last movement of a page.</summary>
public record TransactionCursor(DateTime Date, Guid Id);

public record TransactionTotal(TransactionType Type, Guid? CategoryId, string MemberName, int Count, decimal Total);

/// <param name="SmallCount">How many movements are not over the small amount.</param>
public record MonthTotal(int Year, int Month, TransactionType Type, Guid? CategoryId, decimal Total, int SmallCount, decimal SmallTotal);

public interface IInstallmentRepository : IRepository<CreditCardInstallment>
{
    /// <summary>Moves the paid count from <paramref name="expectedPaid"/>. Returns false if someone else changed it first.</summary>
    Task<bool> TryChangePaidAsync(Guid id, int expectedPaid, int delta, decimal amountDelta, CancellationToken cancellationToken = default);
}

public interface ISavingsGoalRepository : IRepository<SavingsGoal>
{
    Task<bool> AddContributionAsync(Guid id, decimal amount, CancellationToken cancellationToken = default);
}

public interface IHouseholdRepository : IRepository<Household>
{
    /// <summary>Loads a household and blocks other changes to its members until the transaction ends.</summary>
    Task<Household?> LockAsync(Guid id, CancellationToken cancellationToken = default);
}

public interface IChildRepository : IRepository<Child>
{
    /// <summary>Loads a child and blocks other changes to their minutes until the transaction ends.</summary>
    Task<Child?> LockAsync(Guid id, CancellationToken cancellationToken = default);

    /// <summary>Finds a child from any household, for a device that has no session yet.</summary>
    Task<Child?> LockByLinkCodeAsync(string codeHash, CancellationToken cancellationToken = default);
}

public interface IShoppingRepository : IRepository<ShoppingItem>
{
    /// <summary>Returns false if the item is no longer on the list.</summary>
    Task<bool> SetCheckedAsync(Guid id, bool isChecked, CancellationToken cancellationToken = default);

    /// <summary>Takes the items off the list. Returns how many were still on it.</summary>
    Task<int> MarkBoughtAsync(IReadOnlyCollection<Guid> ids, DateTime boughtAtUtc, CancellationToken cancellationToken = default);
}

public interface IPantryRepository : IRepository<PantryItem>
{
    /// <summary>Finds a product by its name, without looking at capitals or accents.</summary>
    Task<PantryItem?> FindByNameAsync(string name, CancellationToken cancellationToken = default);

    /// <summary>There is enough again of the products of the pantry that have the name of one of these shopping items.</summary>
    Task RestockAsync(IReadOnlyCollection<Guid> shoppingItemIds, CancellationToken cancellationToken = default);
}

public interface IUpkeepRepository : IRepository<UpkeepItem>
{
    /// <summary>Loads an item and blocks other changes to it until the transaction ends.</summary>
    Task<UpkeepItem?> LockAsync(Guid id, CancellationToken cancellationToken = default);
}

public interface IInvitationRepository : IRepository<HouseholdInvitation>
{
    /// <summary>Finds an invitation from any household, for someone who has no account yet.</summary>
    Task<HouseholdInvitation?> GetByTokenAsync(string token, CancellationToken cancellationToken = default);

    /// <summary>Forgets the invitations that this email already used, in any household.</summary>
    Task DeleteUsedAsync(string email, CancellationToken cancellationToken = default);
}

public interface IJwtProvider
{
    string GenerateToken(User user);
    string GenerateToken(Child child);
    string HashPassword(string password);
    bool VerifyPassword(string password, string hash);
}

public interface IUnitOfWork : IDisposable
{
    IAccountRepository Accounts { get; }
    IRepository<Category> Categories { get; }
    IRepository<User> Users { get; }
    IHouseholdRepository Households { get; }
    ITransactionRepository Transactions { get; }
    IRepository<RecurringBill> Bills { get; }
    IRepository<BillPayment> BillPayments { get; }
    IInstallmentRepository Installments { get; }
    ISavingsGoalRepository Goals { get; }
    IInvitationRepository Invitations { get; }
    IChildRepository Children { get; }
    IRepository<Chore> Chores { get; }
    IRepository<ChoreCompletion> ChoreCompletions { get; }
    IRepository<ScreenTimeEntry> ScreenTime { get; }
    IShoppingRepository Shopping { get; }
    IPantryRepository Pantry { get; }
    IUpkeepRepository Upkeep { get; }
    Task<int> SaveChangesAsync(CancellationToken cancellationToken = default);
    Task<T> InTransactionAsync<T>(Func<Task<T>> work, CancellationToken cancellationToken = default);

    /// <summary>Reads everything as it is at one moment, even if someone changes it meanwhile.</summary>
    Task<T> SnapshotAsync<T>(Func<Task<T>> read, CancellationToken cancellationToken = default);
}
