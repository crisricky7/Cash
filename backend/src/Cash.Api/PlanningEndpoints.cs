using Cash.Application;
using Cash.Application.Features.Planning;
using Cash.Application.Features.Transactions;
using Cash.Domain;
using Cash.Domain.Entities;
using Cash.Domain.Enums;
using Cash.Domain.Interfaces;
using MediatR;

namespace Cash.Api;

/// <summary>Recurring bills and incomes, card installments and savings goals.</summary>
public static class PlanningEndpoints
{
    public static void MapPlanningEndpoints(this IEndpointRouteBuilder app)
    {
        var bills = app.MapGroup("/api/bills").RequireAuthorization();

        bills.MapGet("", async (IUnitOfWork uow, HouseholdCalendar calendar, CancellationToken ct) =>
        {
            var today = calendar.Today;
            var paid = (await uow.BillPayments.FindAsync(p => p.Year == today.Year && p.Month == today.Month, ct))
                .Select(p => p.RecurringBillId).ToHashSet();
            var all = await uow.Bills.GetAllAsync(ct);
            return all.OrderBy(b => b.DueDayOfMonth)
                .Select(b => new BillResponse(b.Id, b.Name, b.CategoryId, b.Amount, b.DueDayOfMonth, paid.Contains(b.Id), b.EveryMonths, b.DueMonth));
        });

        bills.MapPost("", async (CreateBillRequest req, IUnitOfWork uow, CancellationToken ct) =>
        {
            Ledger.RequireValidAmount(req.Amount);
            RequireDay(req.DueDayOfMonth);
            await CategoryTypeAsync(uow, req.CategoryId, ct);
            var bill = new RecurringBill { Name = RequireText(req.Name), CategoryId = req.CategoryId, Amount = req.Amount, DueDayOfMonth = req.DueDayOfMonth };
            SetFrequency(bill, req);
            await uow.Bills.AddAsync(bill, ct);
            await uow.SaveChangesAsync(ct);
            return Results.Created($"/api/bills/{bill.Id}", new BillResponse(bill.Id, bill.Name, bill.CategoryId, bill.Amount, bill.DueDayOfMonth, false, bill.EveryMonths, bill.DueMonth));
        });

        bills.MapPut("/{id:guid}", async (Guid id, CreateBillRequest req, IUnitOfWork uow, CancellationToken ct) =>
        {
            Ledger.RequireValidAmount(req.Amount);
            RequireDay(req.DueDayOfMonth);
            var bill = await uow.Bills.GetByIdAsync(id, ct);
            if (bill is null) return Results.NotFound();
            // The payments already recorded depend on it.
            if (await CategoryTypeAsync(uow, req.CategoryId, ct) != await CategoryTypeAsync(uow, bill.CategoryId, ct))
                throw new InvalidRequestException("Un pago fijo no se puede convertir en ingreso, ni al revés.");
            (bill.Name, bill.CategoryId, bill.Amount, bill.DueDayOfMonth) = (RequireText(req.Name), req.CategoryId, req.Amount, req.DueDayOfMonth);
            SetFrequency(bill, req);
            await uow.SaveChangesAsync(ct);
            return Results.NoContent();
        });

        bills.MapPost("/{id:guid}/pay", async (Guid id, PayBillRequest req, ISender sender, CancellationToken ct) =>
            Results.Ok(new { transactionId = await sender.Send(new PayBillCommand(id, req.AccountId, req.Amount, req.CategoryId), ct) }));

        bills.MapPost("/{id:guid}/payments", async (Guid id, LinkPaymentRequest req, ISender sender, CancellationToken ct) =>
        {
            await sender.Send(new LinkBillPaymentCommand(id, req.TransactionId), ct);
            return Results.NoContent();
        });

        bills.MapDelete("/{id:guid}", (Guid id, IUnitOfWork uow, CancellationToken ct) => DeleteAsync(uow.Bills, id, uow, ct));

        var installments = app.MapGroup("/api/installments").RequireAuthorization();

        installments.MapGet("", async (IUnitOfWork uow, CancellationToken ct) =>
            (await uow.Installments.GetAllAsync(ct)).Select(InstallmentResponse.From));

        installments.MapPost("", async (CreateInstallmentRequest req, IUnitOfWork uow, CancellationToken ct) =>
        {
            Ledger.RequireValidAmount(req.TotalAmount);
            RequireDay(req.CutOffDay);
            RequireDay(req.DueDay);
            if (req.TotalInstallments is < 1 or > 120 || req.PaidInstallments < 0 || req.PaidInstallments > req.TotalInstallments)
                throw new InvalidRequestException("El número de cuotas no es válido.");
            if (req.TotalAmount < req.TotalInstallments * 0.01m)
                throw new InvalidRequestException("Cada cuota debe ser de al menos un centavo.");
            var item = new CreditCardInstallment
            {
                CardName = RequireText(req.CardName),
                Description = RequireText(req.Description),
                TotalAmount = req.TotalAmount,
                TotalInstallments = req.TotalInstallments,
                CutOffDay = req.CutOffDay,
                DueDay = req.DueDay
            };
            // Installments paid before using the app count without a movement.
            for (var i = 0; i < req.PaidInstallments; i++)
            {
                item.PaidAmount += item.NextQuota;
                item.PaidInstallments++;
            }
            await uow.Installments.AddAsync(item, ct);
            await uow.SaveChangesAsync(ct);
            return Results.Created($"/api/installments/{item.Id}", InstallmentResponse.From(item));
        });

        installments.MapPost("/{id:guid}/pay", async (Guid id, PayInstallmentRequest req, ISender sender, CancellationToken ct) =>
            Results.Ok(new { transactionId = await sender.Send(new PayInstallmentCommand(id, req.AccountId, req.CategoryId), ct) }));

        installments.MapDelete("/{id:guid}", (Guid id, IUnitOfWork uow, CancellationToken ct) => DeleteAsync(uow.Installments, id, uow, ct));

        var goals = app.MapGroup("/api/goals").RequireAuthorization();

        goals.MapGet("", async (IUnitOfWork uow, CancellationToken ct) =>
            (await uow.Goals.GetAllAsync(ct)).OrderBy(g => g.TargetDate).Select(GoalResponse.From));

        goals.MapPost("", async (CreateGoalRequest req, IUnitOfWork uow, CancellationToken ct) =>
        {
            Ledger.RequireValidAmount(req.TargetAmount);
            if (req.CurrentAmount != 0) Ledger.RequireValidAmount(req.CurrentAmount);
            var goal = new SavingsGoal
            {
                Title = RequireText(req.Title),
                TargetAmount = req.TargetAmount,
                CurrentAmount = req.CurrentAmount,
                TargetDate = req.TargetDate.UtcDateTime
            };
            await uow.Goals.AddAsync(goal, ct);
            await uow.SaveChangesAsync(ct);
            return Results.Created($"/api/goals/{goal.Id}", GoalResponse.From(goal));
        });

        // The saved amount is only replaced when it is sent, so editing never undoes a contribution someone else just made.
        goals.MapPut("/{id:guid}", async (Guid id, UpdateGoalRequest req, IUnitOfWork uow, CancellationToken ct) =>
        {
            Ledger.RequireValidAmount(req.TargetAmount);
            if (req.CurrentAmount is { } saved && saved != 0) Ledger.RequireValidAmount(saved);
            var goal = await uow.Goals.GetByIdAsync(id, ct);
            if (goal is null) return Results.NotFound();
            goal.Title = RequireText(req.Title);
            goal.TargetAmount = req.TargetAmount;
            goal.TargetDate = req.TargetDate.UtcDateTime;
            if (req.CurrentAmount is { } current) goal.CurrentAmount = current;
            await uow.SaveChangesAsync(ct);
            return Results.NoContent();
        });

        // Only marks progress. The money stays in its account, so balances do not change.
        goals.MapPost("/{id:guid}/contributions", async (Guid id, ContributionRequest req, IUnitOfWork uow, CancellationToken ct) =>
        {
            Ledger.RequireValidAmount(req.Amount);
            if (!await uow.Goals.AddContributionAsync(id, req.Amount, ct)) return Results.NotFound();
            return Results.Ok(GoalResponse.From((await uow.Goals.GetByIdAsync(id, ct))!));
        });

        goals.MapDelete("/{id:guid}", (Guid id, IUnitOfWork uow, CancellationToken ct) => DeleteAsync(uow.Goals, id, uow, ct));
    }

    internal static string RequireText(string? value) =>
        string.IsNullOrWhiteSpace(value) ? throw new InvalidRequestException("Falta el nombre o la descripción.") : value.Trim();

    private static void RequireDay(int day)
    {
        if (day is < 1 or > 31) throw new InvalidRequestException("El día debe estar entre 1 y 31.");
    }

    // An older app does not send them, and must not change them.
    private static void SetFrequency(RecurringBill bill, CreateBillRequest req)
    {
        if (req.EveryMonths is { } every) bill.EveryMonths = RecurringBill.Frequencies.Contains(every) ? every : throw new InvalidRequestException("Un pago fijo se repite cada 1, 2, 3, 6 o 12 meses.");
        if (req.DueMonth is { } month) bill.DueMonth = month is >= 1 and <= 12 ? month : throw new InvalidRequestException("El mes debe estar entre 1 y 12.");
    }

    private static async Task<TransactionType> CategoryTypeAsync(IUnitOfWork uow, Guid id, CancellationToken ct) =>
        (await uow.Categories.GetByIdAsync(id, ct) ?? throw new KeyNotFoundException("La categoría no existe.")).Type;

    internal static async Task<IResult> DeleteAsync<T>(IRepository<T> repository, Guid id, IUnitOfWork uow, CancellationToken ct) where T : class
    {
        var entity = await repository.GetByIdAsync(id, ct);
        if (entity is null) return Results.NotFound();
        repository.Delete(entity);
        await uow.SaveChangesAsync(ct);
        return Results.NoContent();
    }
}

public record CreateBillRequest(string? Name, Guid CategoryId, decimal Amount, int DueDayOfMonth, int? EveryMonths = null, int? DueMonth = null);
public record PayBillRequest(Guid AccountId, decimal? Amount, Guid? CategoryId = null);
public record LinkPaymentRequest(Guid TransactionId);
public record BillResponse(Guid Id, string Name, Guid CategoryId, decimal Amount, int DueDayOfMonth, bool IsPaidThisMonth, int EveryMonths, int DueMonth);
public record CreateInstallmentRequest(string? CardName, string? Description, decimal TotalAmount, int TotalInstallments, int PaidInstallments = 0, int CutOffDay = 15, int DueDay = 2);
public record PayInstallmentRequest(Guid AccountId, Guid CategoryId);
public record InstallmentResponse(Guid Id, string CardName, string Description, decimal TotalAmount, int TotalInstallments, int PaidInstallments, decimal PaidAmount, decimal MonthlyQuota, decimal NextQuota, int CutOffDay, int DueDay)
{
    public static InstallmentResponse From(CreditCardInstallment i) =>
        new(i.Id, i.CardName, i.Description, i.TotalAmount, i.TotalInstallments, i.PaidInstallments, i.PaidAmount, i.MonthlyQuota, i.NextQuota, i.CutOffDay, i.DueDay);
}
public record CreateGoalRequest(string? Title, decimal TargetAmount, DateTimeOffset TargetDate, decimal CurrentAmount = 0);
public record UpdateGoalRequest(string? Title, decimal TargetAmount, DateTimeOffset TargetDate, decimal? CurrentAmount = null);
public record ContributionRequest(decimal Amount);
public record GoalResponse(Guid Id, string Title, decimal TargetAmount, decimal CurrentAmount, DateTime TargetDate)
{
    public static GoalResponse From(SavingsGoal g) => new(g.Id, g.Title, g.TargetAmount, g.CurrentAmount, g.TargetDate);
}
