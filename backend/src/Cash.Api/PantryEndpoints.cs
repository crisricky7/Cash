using Cash.Domain;
using Cash.Domain.Entities;
using Cash.Domain.Interfaces;

namespace Cash.Api;

/// <summary>What the household has at home, what is running out and what expires.</summary>
public static class PantryEndpoints
{
    private const int MaxItems = 300;

    public static void MapPantryEndpoints(this IEndpointRouteBuilder app)
    {
        var pantry = app.MapGroup("/api/pantry").RequireAuthorization();

        pantry.MapGet("", async (IUnitOfWork uow, CancellationToken ct) =>
            (await uow.Pantry.GetAllAsync(ct)).OrderBy(i => i.Name).Select(i => new { i.Id, i.Name, i.Level, i.ExpiresOn }));

        pantry.MapPost("", (PantryItemRequest req, IUnitOfWork uow, ICurrentUser user, CancellationToken ct) => OneAtATimeAsync(uow, user, async () =>
        {
            var item = new PantryItem { Id = req.Id ?? Guid.NewGuid(), Name = RequireName(req.Name), ExpiresOn = req.ExpiresOn };
            // The app may send it again after losing the connection, or someone else may have added it.
            if (await uow.Pantry.AnyAsync(i => i.Id == item.Id, ct)) return Results.Ok(new { item.Id });
            if (await uow.Pantry.FindByNameAsync(item.Name, ct) is { } same) return Results.Ok(new { same.Id });
            if ((await uow.Pantry.GetAllAsync(ct)).Count >= MaxItems)
                throw new ConflictException($"La despensa admite hasta {MaxItems} productos.");
            await uow.Pantry.AddAsync(item, ct);
            await uow.SaveChangesAsync(ct);
            return Results.Created($"/api/pantry/{item.Id}", new { item.Id });
        }, ct));

        pantry.MapPut("/{id:guid}", (Guid id, PantryItemRequest req, IUnitOfWork uow, ICurrentUser user, CancellationToken ct) => OneAtATimeAsync(uow, user, async () =>
        {
            var name = RequireName(req.Name);
            if (await uow.Pantry.GetByIdAsync(id, ct) is not { } item) return Results.NotFound();
            if (await uow.Pantry.FindByNameAsync(name, ct) is { } same && same.Id != id)
                throw new ConflictException("Ya hay un producto con ese nombre en la despensa.");
            (item.Name, item.ExpiresOn) = (name, req.ExpiresOn);
            await uow.SaveChangesAsync(ct);
            return Results.NoContent();
        }, ct));

        pantry.MapPut("/{id:guid}/level", async (Guid id, PantryLevelRequest req, IUnitOfWork uow, CancellationToken ct) =>
        {
            if (!Enum.IsDefined(req.Level)) throw new InvalidRequestException("Elige cuánto queda.");
            if (await uow.Pantry.GetByIdAsync(id, ct) is not { } item) return Results.NotFound();
            item.SetLevel(req.Level);
            await uow.SaveChangesAsync(ct);
            return Results.NoContent();
        });

        pantry.MapDelete("/{id:guid}", (Guid id, IUnitOfWork uow, CancellationToken ct) => PlanningEndpoints.DeleteAsync(uow.Pantry, id, uow, ct));
    }

    /// <summary>Two people of a household who write the same name at once must not leave it twice.</summary>
    private static Task<IResult> OneAtATimeAsync(IUnitOfWork uow, ICurrentUser user, Func<Task<IResult>> change, CancellationToken ct) => uow.InTransactionAsync(async () =>
    {
        await uow.Households.LockAsync(user.HouseholdId ?? Guid.Empty, ct);
        return await change();
    }, ct);

    private static string RequireName(string? text)
    {
        var name = PlanningEndpoints.RequireText(text);
        return name.Length <= 100 ? name : throw new InvalidRequestException("El nombre o la cantidad es muy largo.");
    }
}

public record PantryItemRequest(string? Name, DateOnly? ExpiresOn = null, Guid? Id = null);
public record PantryLevelRequest(PantryLevel Level);
