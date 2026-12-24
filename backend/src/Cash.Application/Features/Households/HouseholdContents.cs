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
        || await uow.Accounts.AnyAsync(a => a.Balance != 0, ct);
}
