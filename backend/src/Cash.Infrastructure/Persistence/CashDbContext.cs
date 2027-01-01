using Cash.Domain.Entities;
using Cash.Domain.Interfaces;
using Microsoft.EntityFrameworkCore;

namespace Cash.Infrastructure.Persistence;

public class CashDbContext(DbContextOptions<CashDbContext> options, ICurrentUser currentUser) : DbContext(options)
{
    public DbSet<Household> Households => Set<Household>();
    public DbSet<User> Users => Set<User>();
    public DbSet<Account> Accounts => Set<Account>();
    public DbSet<Category> Categories => Set<Category>();
    public DbSet<Transaction> Transactions => Set<Transaction>();
    public DbSet<RecurringBill> RecurringBills => Set<RecurringBill>();
    public DbSet<BillPayment> BillPayments => Set<BillPayment>();
    public DbSet<CreditCardInstallment> Installments => Set<CreditCardInstallment>();
    public DbSet<SavingsGoal> Goals => Set<SavingsGoal>();
    public DbSet<HouseholdInvitation> Invitations => Set<HouseholdInvitation>();

    public DbSet<Child> Children => Set<Child>();
    public DbSet<Chore> Chores => Set<Chore>();
    public DbSet<ChoreCompletion> ChoreCompletions => Set<ChoreCompletion>();
    public DbSet<ScreenTimeEntry> ScreenTime => Set<ScreenTimeEntry>();
    public DbSet<ShoppingItem> ShoppingItems => Set<ShoppingItem>();
    public DbSet<PantryItem> PantryItems => Set<PantryItem>();
    public DbSet<UpkeepItem> UpkeepItems => Set<UpkeepItem>();

    private Guid? CurrentHouseholdId => currentUser.HouseholdId;

    protected override void OnModelCreating(ModelBuilder modelBuilder)
    {
        PlainText.Register(modelBuilder);
        modelBuilder.Entity<User>(e =>
        {
            e.HasIndex(x => x.Email).IsUnique();
            // A recovery code works once, even when two requests use it at the same time.
            e.Property(x => x.RecoveryCodeHash).IsConcurrencyToken();
            e.Property(x => x.SessionVersion).IsConcurrencyToken();
            e.HasOne<Household>().WithMany().HasForeignKey(x => x.HouseholdId).OnDelete(DeleteBehavior.Restrict);
        });
        modelBuilder.Entity<Account>(e =>
        {
            OwnedByHousehold(e);
            e.Property(x => x.Balance).HasColumnType("numeric(18,2)");
        });
        modelBuilder.Entity<Category>(e =>
        {
            OwnedByHousehold(e);
            e.Property(x => x.MonthlyBudget).HasColumnType("numeric(18,2)");
        });
        modelBuilder.Entity<Transaction>(e =>
        {
            OwnedByHousehold(e);
            e.HasIndex(x => new { x.HouseholdId, x.Date });
            e.Property(x => x.Amount).HasColumnType("numeric(18,2)");
            // Restrict: deleting an account or category must never erase the movement history.
            e.HasOne(x => x.Account).WithMany().HasForeignKey(x => x.AccountId).OnDelete(DeleteBehavior.Restrict);
            e.HasOne(x => x.DestinationAccount).WithMany().HasForeignKey(x => x.DestinationAccountId).OnDelete(DeleteBehavior.Restrict);
            e.HasOne(x => x.Category).WithMany().HasForeignKey(x => x.CategoryId).OnDelete(DeleteBehavior.Restrict);
            e.HasOne(x => x.User).WithMany().HasForeignKey(x => x.UserId).OnDelete(DeleteBehavior.SetNull);
            e.HasOne<CreditCardInstallment>().WithMany().HasForeignKey(x => x.InstallmentId).OnDelete(DeleteBehavior.SetNull);
        });
        modelBuilder.Entity<RecurringBill>(e =>
        {
            OwnedByHousehold(e);
            e.Property(x => x.Amount).HasColumnType("numeric(18,2)");
            e.Property(x => x.EveryMonths).HasDefaultValue(1);
            e.Property(x => x.DueMonth).HasDefaultValue(1);
            e.HasOne<Category>().WithMany().HasForeignKey(x => x.CategoryId).OnDelete(DeleteBehavior.Restrict);
        });
        modelBuilder.Entity<BillPayment>(e =>
        {
            OwnedByHousehold(e);
            e.HasIndex(x => new { x.RecurringBillId, x.Year, x.Month }).IsUnique();
            e.HasOne<RecurringBill>().WithMany().HasForeignKey(x => x.RecurringBillId).OnDelete(DeleteBehavior.Cascade);
            // Deleting the movement makes the bill pending again.
            e.HasOne<Transaction>().WithMany().HasForeignKey(x => x.TransactionId).OnDelete(DeleteBehavior.Cascade);
        });
        modelBuilder.Entity<CreditCardInstallment>(e =>
        {
            OwnedByHousehold(e);
            e.Property(x => x.TotalAmount).HasColumnType("numeric(18,2)");
            e.Property(x => x.PaidAmount).HasColumnType("numeric(18,2)");
        });
        modelBuilder.Entity<SavingsGoal>(e =>
        {
            OwnedByHousehold(e);
            e.Property(x => x.TargetAmount).HasColumnType("numeric(18,2)");
            e.Property(x => x.CurrentAmount).HasColumnType("numeric(18,2)");
        });
        modelBuilder.Entity<HouseholdInvitation>(e =>
        {
            OwnedByHousehold(e);
            e.HasIndex(x => x.InvitationToken).IsUnique();
            // Two people cannot accept the same invitation at once.
            e.Property(x => x.Status).IsConcurrencyToken();
        });
        modelBuilder.Entity<Child>(e =>
        {
            OwnedByHousehold(e);
            e.HasIndex(x => x.LinkCodeHash).IsUnique();
        });
        modelBuilder.Entity<Chore>(e =>
        {
            OwnedByHousehold(e);
            e.HasOne<Child>().WithMany().HasForeignKey(x => x.ChildId).OnDelete(DeleteBehavior.Cascade);
        });
        modelBuilder.Entity<ChoreCompletion>(e =>
        {
            OwnedByHousehold(e);
            // A rejected chore can be tried again in the same period.
            e.HasIndex(x => new { x.ChoreId, x.Period }).IsUnique().HasFilter($"\"Status\" <> {(int)ChoreStatus.Rejected}");
            e.HasOne<Child>().WithMany().HasForeignKey(x => x.ChildId).OnDelete(DeleteBehavior.Cascade);
            e.HasOne<Chore>().WithMany().HasForeignKey(x => x.ChoreId).OnDelete(DeleteBehavior.Cascade);
        });
        modelBuilder.Entity<ScreenTimeEntry>(e =>
        {
            OwnedByHousehold(e);
            e.HasIndex(x => new { x.ChildId, x.Date });
            e.HasOne<Child>().WithMany().HasForeignKey(x => x.ChildId).OnDelete(DeleteBehavior.Cascade);
        });
        modelBuilder.Entity<ShoppingItem>(e =>
        {
            OwnedByHousehold(e);
            e.HasIndex(x => new { x.HouseholdId, x.BoughtAt });
            e.Property(x => x.Price).HasColumnType("numeric(18,2)");
        });
        modelBuilder.Entity<PantryItem>(OwnedByHousehold);
        modelBuilder.Entity<UpkeepItem>(OwnedByHousehold);
    }

    private void OwnedByHousehold<T>(Microsoft.EntityFrameworkCore.Metadata.Builders.EntityTypeBuilder<T> entity) where T : class, IHouseholdOwned
    {
        entity.HasQueryFilter(x => x.HouseholdId == CurrentHouseholdId);
        entity.HasOne<Household>().WithMany().HasForeignKey(x => x.HouseholdId).OnDelete(DeleteBehavior.Cascade);
    }

    public override Task<int> SaveChangesAsync(bool acceptAllChangesOnSuccess, CancellationToken cancellationToken = default)
    {
        foreach (var entry in ChangeTracker.Entries<IHouseholdOwned>())
        {
            if (entry.State == EntityState.Added && entry.Entity.HouseholdId == Guid.Empty)
                entry.Entity.HouseholdId = CurrentHouseholdId ?? throw new InvalidOperationException("No hay un hogar activo.");
        }
        return base.SaveChangesAsync(acceptAllChangesOnSuccess, cancellationToken);
    }
}
