using System.Linq.Expressions;
using Cash.Domain.Entities;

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
}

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

public interface IInvitationRepository : IRepository<HouseholdInvitation>
{
    /// <summary>Finds an invitation from any household, for someone who has no account yet.</summary>
    Task<HouseholdInvitation?> GetByTokenAsync(string token, CancellationToken cancellationToken = default);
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
    Task<int> SaveChangesAsync(CancellationToken cancellationToken = default);
    Task<T> InTransactionAsync<T>(Func<Task<T>> work, CancellationToken cancellationToken = default);
}
