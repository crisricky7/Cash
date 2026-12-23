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
            var account = new Account
            {
                Name = PlanningEndpoints.RequireText(req.Name),
                AccountType = string.IsNullOrWhiteSpace(req.AccountType) ? "Billetera Digital" : req.AccountType.Trim(),
                Balance = req.InitialBalance,
                Currency = string.IsNullOrWhiteSpace(req.Currency) ? "USD" : req.Currency
            };
            await uow.Accounts.AddAsync(account, ct);
            await uow.SaveChangesAsync(ct);
            return Results.Created($"/api/catalogs/accounts/{account.Id}", account);
        });

        group.MapPost("/accounts/transfer", async (TransferBalanceRequest req, ISender sender, CancellationToken ct) =>
            Results.Ok(await sender.Send(new TransferCommand(req.SourceAccountId, req.DestinationAccountId, req.Amount), ct)));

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
            if (req.MonthlyBudget < 0) throw new InvalidRequestException("El presupuesto no puede ser negativo.");
            var category = new Category
            {
                Name = PlanningEndpoints.RequireText(req.Name),
                Type = req.Type,
                MonthlyBudget = req.Type == TransactionType.Expense ? req.MonthlyBudget : 0m,
                Icon = string.IsNullOrWhiteSpace(req.Icon) ? "category" : req.Icon
            };
            await uow.Categories.AddAsync(category, ct);
            await uow.SaveChangesAsync(ct);
            return Results.Created($"/api/catalogs/categories/{category.Id}", category);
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
}

public record CreateAccountRequest(string Name, string AccountType, decimal InitialBalance, string Currency = "USD");
public record TransferBalanceRequest(Guid SourceAccountId, Guid DestinationAccountId, decimal Amount);
public record CreateCategoryRequest(string Name, TransactionType Type, decimal MonthlyBudget, string Icon = "category");
