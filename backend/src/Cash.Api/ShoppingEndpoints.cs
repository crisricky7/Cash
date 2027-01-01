using Cash.Application.Features.Shopping;
using Cash.Application.Features.Transactions;
using Cash.Domain;
using Cash.Domain.Entities;
using Cash.Domain.Interfaces;
using Cash.Infrastructure.Persistence;
using MediatR;

namespace Cash.Api;

/// <summary>The household's shopping list.</summary>
public static class ShoppingEndpoints
{
    private const int MaxItems = 300;
    private const int MaxSuggestions = 30;

    public static void MapShoppingEndpoints(this IEndpointRouteBuilder app)
    {
        var shopping = app.MapGroup("/api/shopping").RequireAuthorization();

        shopping.MapGet("", async (IUnitOfWork uow, CancellationToken ct) =>
        {
            var since = DateTime.UtcNow.AddDays(-180);
            var items = await uow.Shopping.FindAsync(i => i.BoughtAt == null || i.BoughtAt >= since, ct);
            return Results.Ok(new
            {
                items = items.Where(i => i.BoughtAt is null).OrderBy(i => i.CreatedAt)
                    .Select(i => new { i.Id, i.Name, i.Quantity, i.Price, i.AddedBy, i.IsChecked }),
                frequent = items.Where(i => i.BoughtAt is not null).GroupBy(i => PlainText.Of(i.Name))
                    .Select(g => (Times: g.Count(), Last: g.MaxBy(i => i.BoughtAt)!))
                    .OrderByDescending(g => g.Times).ThenByDescending(g => g.Last.BoughtAt).Take(MaxSuggestions)
                    .Select(g => new { g.Last.Name, g.Last.Quantity, g.Last.Price })
            });
        });

        shopping.MapPost("", async (ShoppingItemRequest req, IUnitOfWork uow, ICurrentUser user, CancellationToken ct) =>
        {
            var item = new ShoppingItem { Id = req.Id ?? Guid.NewGuid(), AddedBy = user.FullName };
            Fill(item, req);
            // The app may send it again after losing the connection.
            if (await uow.Shopping.AnyAsync(i => i.Id == item.Id, ct)) return Results.Ok(new { item.Id });
            if ((await uow.Shopping.FindAsync(i => i.BoughtAt == null, ct)).Count >= MaxItems)
                throw new ConflictException($"La lista admite hasta {MaxItems} productos.");
            await uow.Shopping.AddAsync(item, ct);
            await uow.SaveChangesAsync(ct);
            return Results.Created($"/api/shopping/{item.Id}", new { item.Id });
        });

        shopping.MapPut("/{id:guid}", async (Guid id, ShoppingItemRequest req, IUnitOfWork uow, CancellationToken ct) =>
        {
            var item = await uow.Shopping.GetByIdAsync(id, ct);
            if (item is null || item.BoughtAt is not null) return Results.NotFound();
            Fill(item, req);
            await uow.SaveChangesAsync(ct);
            return Results.NoContent();
        });

        shopping.MapPut("/{id:guid}/checked", async (Guid id, CheckItemRequest req, IUnitOfWork uow, CancellationToken ct) =>
            await uow.Shopping.SetCheckedAsync(id, req.IsChecked, ct) ? Results.NoContent() : Results.NotFound());

        shopping.MapDelete("/{id:guid}", async (Guid id, IUnitOfWork uow, CancellationToken ct) =>
            await uow.Shopping.AnyAsync(i => i.Id == id && i.BoughtAt == null, ct) ? await PlanningEndpoints.DeleteAsync(uow.Shopping, id, uow, ct) : Results.NotFound());

        shopping.MapPost("/checkout", async (CheckoutCommand cmd, ISender sender, CancellationToken ct) =>
            Results.Ok(new { transactionId = await sender.Send(cmd, ct) }));
    }

    private static void Fill(ShoppingItem item, ShoppingItemRequest req)
    {
        item.Name = PlanningEndpoints.RequireText(req.Name);
        item.Quantity = req.Quantity?.Trim() ?? "";
        if (item.Name.Length > 100 || item.Quantity.Length > 40) throw new InvalidRequestException("El nombre o la cantidad es muy largo.");
        if (req.Price is { } price) Ledger.RequireValidAmount(price);
        item.Price = req.Price;
    }
}

public record ShoppingItemRequest(string? Name, string? Quantity = null, decimal? Price = null, Guid? Id = null);
public record CheckItemRequest(bool IsChecked);
