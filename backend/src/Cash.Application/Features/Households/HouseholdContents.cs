using Cash.Domain.Interfaces;

namespace Cash.Application.Features.Households;

public static class HouseholdContents
{
    /// <summary>Tells if the current household holds anything that someone typed, beyond what a new one starts with.</summary>
    public static async Task<bool> HasDataAsync(IUnitOfWork uow, CancellationToken ct) =>
        await uow.Transactions.AnyAsync(_ => true, ct)
        || await uow.Bills.AnyAsync(_ => true, ct)
        || await uow.Installments.AnyAsync(_ => true, ct)
        || await uow.Goals.AnyAsync(_ => true, ct)
        || await uow.Children.AnyAsync(_ => true, ct)
        || await uow.Shopping.AnyAsync(_ => true, ct)
        || await uow.Pantry.AnyAsync(_ => true, ct)
        || await uow.Upkeep.AnyAsync(_ => true, ct)
        || await uow.Accounts.AnyAsync(a => a.Balance != 0, ct);

    /// <summary>Tells if the accounts or categories differ from the ones a new household starts with.</summary>
    public static async Task<bool> HasCustomCatalogsAsync(IUnitOfWork uow, CancellationToken ct)
    {
        var accounts = (await uow.Accounts.GetAllAsync(ct)).Select(a => (a.Name, a.AccountType));
        var categories = (await uow.Categories.GetAllAsync(ct)).Select(c => (c.Name, c.Type, c.MonthlyBudget, c.Bucket503020));
        return !accounts.ToHashSet().SetEquals(HouseholdDefaults.Accounts(Guid.Empty).Select(a => (a.Name, a.AccountType)))
            || !categories.ToHashSet().SetEquals(HouseholdDefaults.Categories(Guid.Empty).Select(c => (c.Name, c.Type, c.MonthlyBudget, c.Bucket503020)));
    }
}
