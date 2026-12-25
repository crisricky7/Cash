using Cash.Application.Features.Transactions.Commands;
using Cash.Domain;
using Cash.Domain.Entities;
using Cash.Domain.Enums;
using Cash.Domain.Interfaces;
using MediatR;

namespace Cash.Api;

public static class CatalogsEndpoints
{
    public static void MapCatalogsCrudEndpoints(this IEndpointRouteBuilder app)
    {
        var group = app.MapGroup("/api/catalogs").RequireAuthorization();

        group.MapPost("/accounts", async (CreateAccountRequest req, IUnitOfWork uow, CancellationToken ct) =>
        {
            var name = PlanningEndpoints.RequireText(req.Name);
            await RequireFreeAccountNameAsync(uow, name, null, ct);
            var account = new Account
            {
                Name = name,
                AccountType = string.IsNullOrWhiteSpace(req.AccountType) ? "Billetera Digital" : req.AccountType.Trim(),
                Balance = req.InitialBalance,
                DueDate = req.DueDate,
                Currency = string.IsNullOrWhiteSpace(req.Currency) ? "USD" : req.Currency
            };
            await uow.Accounts.AddAsync(account, ct);
            await uow.SaveChangesAsync(ct);
            return Results.Created($"/api/catalogs/accounts/{account.Id}", account);
        });

        // The balance is only replaced when it is sent, so renaming never undoes a movement someone else just recorded.
        group.MapPut("/accounts/{id:guid}", async (Guid id, UpdateAccountRequest req, IUnitOfWork uow, CancellationToken ct) =>
        {
            var name = PlanningEndpoints.RequireText(req.Name);
            var type = PlanningEndpoints.RequireText(req.AccountType);
            await RequireFreeAccountNameAsync(uow, name, id, ct);
            return await uow.Accounts.UpdateDetailsAsync(id, name, type, req.Balance, ct) ? Results.NoContent() : Results.NotFound();
        });

        // Separate from the other details, so changing them never undoes a date someone else just set.
        group.MapPut("/accounts/{id:guid}/due-date", async (Guid id, SetDueDateRequest req, IUnitOfWork uow, CancellationToken ct) =>
        {
            var account = await uow.Accounts.GetByIdAsync(id, ct);
            if (account is null) return Results.NotFound();
            account.DueDate = req.DueDate;
            await uow.SaveChangesAsync(ct);
            return Results.NoContent();
        });

        group.MapPost("/accounts/transfer", async (TransferBalanceRequest req, ISender sender, CancellationToken ct) =>
            Results.Ok(await sender.Send(new TransferCommand(req.SourceAccountId, req.DestinationAccountId, req.Amount, req.Description, req.Date, req.Id), ct)));

        group.MapDelete("/accounts/{id:guid}", async (Guid id, IUnitOfWork uow, CancellationToken ct) =>
        {
            var acc = await uow.Accounts.GetByIdAsync(id, ct);
            if (acc is null) return Results.NotFound();
            if (await uow.Transactions.AnyAsync(t => t.AccountId == id || t.DestinationAccountId == id, ct))
                throw new ConflictException("La cuenta tiene movimientos, así que no se puede eliminar.");
            uow.Accounts.Delete(acc);
            await uow.SaveChangesAsync(ct);
            return Results.NoContent();
        });

        group.MapPost("/categories", async (CreateCategoryRequest req, IUnitOfWork uow, CancellationToken ct) =>
        {
            if (req.Type is not (TransactionType.Income or TransactionType.Expense))
                throw new InvalidRequestException("La categoría debe ser de ingreso o de gasto.");
            var name = PlanningEndpoints.RequireText(req.Name);
            await RequireValidCategoryAsync(uow, name, req.MonthlyBudget, null, ct);
            var category = new Category
            {
                Name = name,
                Bucket503020 = string.IsNullOrWhiteSpace(req.Bucket503020) ? "Necesidades (50%)" : req.Bucket503020,
                Type = req.Type,
                MonthlyBudget = req.Type == TransactionType.Expense ? req.MonthlyBudget : 0m,
                Icon = string.IsNullOrWhiteSpace(req.Icon) ? "category" : req.Icon
            };
            await uow.Categories.AddAsync(category, ct);
            await uow.SaveChangesAsync(ct);
            return Results.Created($"/api/catalogs/categories/{category.Id}", category);
        });

        // The type stays the same, because the movements already recorded depend on it.
        group.MapPut("/categories/{id:guid}", async (Guid id, UpdateCategoryRequest req, IUnitOfWork uow, CancellationToken ct) =>
        {
            var name = PlanningEndpoints.RequireText(req.Name);
            await RequireValidCategoryAsync(uow, name, req.MonthlyBudget, id, ct);
            var category = await uow.Categories.GetByIdAsync(id, ct);
            if (category is null) return Results.NotFound();
            category.Name = name;
            if (category.Type == TransactionType.Expense)
            {
                category.MonthlyBudget = req.MonthlyBudget;
                if (!string.IsNullOrWhiteSpace(req.Bucket503020)) category.Bucket503020 = req.Bucket503020;
            }
            await uow.SaveChangesAsync(ct);
            return Results.NoContent();
        });

        group.MapDelete("/categories/{id:guid}", async (Guid id, IUnitOfWork uow, CancellationToken ct) =>
        {
            var cat = await uow.Categories.GetByIdAsync(id, ct);
            if (cat is null) return Results.NotFound();
            if (await uow.Transactions.AnyAsync(t => t.CategoryId == id, ct) || await uow.Bills.AnyAsync(b => b.CategoryId == id, ct))
                throw new ConflictException("La categoría tiene movimientos o pagos fijos, así que no se puede eliminar.");
            uow.Categories.Delete(cat);
            await uow.SaveChangesAsync(ct);
            return Results.NoContent();
        });
    }

    private static async Task RequireValidCategoryAsync(IUnitOfWork uow, string name, decimal budget, Guid? exceptId, CancellationToken ct)
    {
        if (budget < 0) throw new InvalidRequestException("El presupuesto no puede ser negativo.");
        if ((await uow.Categories.GetAllAsync(ct)).Any(c => c.Id != exceptId && string.Equals(c.Name, name, StringComparison.OrdinalIgnoreCase)))
            throw new ConflictException("Ya existe una categoría con ese nombre.");
    }

    private static async Task RequireFreeAccountNameAsync(IUnitOfWork uow, string name, Guid? exceptId, CancellationToken ct)
    {
        var accounts = await uow.Accounts.GetAllAsync(ct);
        if (accounts.Any(a => a.Id != exceptId && string.Equals(a.Name, name, StringComparison.OrdinalIgnoreCase)))
            throw new ConflictException("Ya existe una cuenta con ese nombre.");
    }
}

public record CreateAccountRequest(string? Name, string? AccountType, decimal InitialBalance, string Currency = "USD", DateOnly? DueDate = null);
public record UpdateAccountRequest(string? Name, string? AccountType, decimal? Balance);
public record SetDueDateRequest(DateOnly? DueDate);
public record TransferBalanceRequest(Guid SourceAccountId, Guid DestinationAccountId, decimal Amount, string? Description = null, DateTimeOffset? Date = null, Guid? Id = null);
public record CreateCategoryRequest(string? Name, TransactionType Type, decimal MonthlyBudget, string Icon = "category", string? Bucket503020 = null);
public record UpdateCategoryRequest(string? Name, decimal MonthlyBudget, string? Bucket503020 = null);
