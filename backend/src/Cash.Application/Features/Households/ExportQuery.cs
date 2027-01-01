using Cash.Application.Features.Chores;
using Cash.Domain.Entities;
using Cash.Domain.Interfaces;
using MediatR;

namespace Cash.Application.Features.Households;

/// <summary>
/// Everything that the household recorded, as <see cref="ImportCommand"/> takes it. Its people and the children's
/// devices are left out: they join again.
/// </summary>
public record ExportQuery : IRequest<ImportCommand>;

public class ExportQueryHandler(IUnitOfWork unitOfWork) : IRequestHandler<ExportQuery, ImportCommand>
{
    public Task<ImportCommand> Handle(ExportQuery request, CancellationToken ct) => unitOfWork.SnapshotAsync(async () =>
    {
        var accounts = await unitOfWork.Accounts.GetAllAsync(ct);
        var categories = await unitOfWork.Categories.GetAllAsync(ct);
        var accountNames = accounts.ToDictionary(a => a.Id, a => a.Name);
        var categoryNames = categories.ToDictionary(c => c.Id, c => c.Name);
        var paidBills = (await unitOfWork.BillPayments.GetAllAsync(ct)).ToLookup(p => p.TransactionId, p => p.RecurringBillId.ToString());

        return new ImportCommand(
            [.. accounts.OrderBy(a => a.CreatedAt).ThenBy(a => a.Name).Select(a => new ImportedAccount(a.Name, a.AccountType, a.Balance, a.DueDate))],
            [.. categories.OrderBy(c => c.Name).Select(c => new ImportedCategory(c.Name, c.Type, c.MonthlyBudget, c.Bucket503020))],
            [.. (await unitOfWork.Transactions.GetAllAsync(ct)).OrderByDescending(t => t.Date).Select(t => new ImportedMovement(
                t.Description, t.Amount, t.Type, t.CategoryId is { } category ? categoryNames[category] : null, accountNames[t.AccountId],
                t.DestinationAccountId is { } destination ? accountNames[destination] : null, t.MemberName, t.Date, paidBills[t.Id].FirstOrDefault(), t.InstallmentId?.ToString()))],
            [.. (await unitOfWork.Bills.GetAllAsync(ct)).OrderBy(b => b.DueDayOfMonth).ThenBy(b => b.Name).Select(b => new ImportedBill(
                b.Id.ToString(), b.Name, categoryNames[b.CategoryId], b.Amount, b.DueDayOfMonth, b.EveryMonths, b.DueMonth))],
            [.. (await unitOfWork.Installments.GetAllAsync(ct)).OrderBy(i => i.Description).Select(i => new ImportedInstallment(
                i.Id.ToString(), i.CardName, i.Description, i.TotalAmount, i.TotalInstallments, i.PaidInstallments, i.PaidAmount, i.CutOffDay, i.DueDay))],
            [.. (await unitOfWork.Goals.GetAllAsync(ct)).OrderBy(g => g.TargetDate).Select(g => new ImportedGoal(g.Title, g.TargetAmount, g.CurrentAmount, g.TargetDate))],
            await ChildrenAsync(ct),
            [.. (await unitOfWork.Shopping.GetAllAsync(ct)).OrderBy(i => i.CreatedAt).Select(i => new ImportedShoppingItem(
                i.Name, i.Quantity, i.Price, i.IsChecked, i.CreatedAt, i.BoughtAt, i.AddedBy))],
            [.. (await unitOfWork.Pantry.GetAllAsync(ct)).OrderBy(i => i.Name).Select(i => new ImportedPantryItem(i.Name, i.Level, i.ExpiresOn))],
            [.. (await unitOfWork.Upkeep.GetAllAsync(ct)).OrderBy(i => i.CreatedAt).Select(i => new ImportedUpkeep(
                i.Title, i.Kind, i.DueDate, i.EveryMonths, i.NoticeDays, i.Note, i.LastDoneOn))]);
    }, ct);

    private async Task<IReadOnlyList<ImportedChild>> ChildrenAsync(CancellationToken ct)
    {
        var chores = (await unitOfWork.Chores.GetAllAsync(ct)).ToLookup(c => c.ChildId);
        var completions = (await unitOfWork.ChoreCompletions.GetAllAsync(ct)).ToLookup(c => c.ChildId);
        var entries = (await unitOfWork.ScreenTime.GetAllAsync(ct)).ToLookup(e => e.ChildId);
        // A timer that is running is left out, or it would use up the minutes before anyone restores the copy.
        return [.. (await unitOfWork.Children.GetAllAsync(ct)).OrderBy(c => c.CreatedAt).Select(c => new ImportedChild(c.Name, null,
            [.. chores[c.Id].OrderBy(x => x.CreatedAt).Select(x => new ImportedChore(x.Id.ToString(), x.Title, x.Minutes, x.Repeat, x.CreatedAt, x.Days))],
            [.. completions[c.Id].OrderBy(x => x.CreatedAt).Select(x => new ImportedCompletion(x.ChoreId.ToString(), x.Title, x.Minutes, x.Period, x.Status, x.CreatedAt))],
            [.. entries[c.Id].OrderBy(x => x.Date).Select(x => new ImportedScreenTime(x.Minutes, x.Description, x.Date))],
            c.DailyLimitMinutes, c.AllowedFromMinute, c.AllowedToMinute, c.UsageDay, c.UsageDayMinutes,
            c.HasWeekendLimits ? ScreenTime.WeekendLimits(c) : null))];
    }
}
