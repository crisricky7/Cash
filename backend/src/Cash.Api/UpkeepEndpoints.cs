using Cash.Application.Features.Upkeep;
using Cash.Domain;
using Cash.Domain.Entities;
using Cash.Domain.Interfaces;
using MediatR;

namespace Cash.Api;

/// <summary>The maintenance of the home and what expires, such as documents, insurance and warranties.</summary>
public static class UpkeepEndpoints
{
    private const int MaxItems = 300;

    public static void MapUpkeepEndpoints(this IEndpointRouteBuilder app)
    {
        var upkeep = app.MapGroup("/api/upkeep").RequireAuthorization();

        upkeep.MapGet("", async (IUnitOfWork uow, CancellationToken ct) =>
            (await uow.Upkeep.GetAllAsync(ct)).OrderBy(i => i.DueDate ?? DateOnly.MaxValue).ThenBy(i => i.CreatedAt).Select(UpkeepResponse.From));

        upkeep.MapPost("", async (UpkeepRequest req, IUnitOfWork uow, CancellationToken ct) =>
        {
            var item = new UpkeepItem { Id = req.Id ?? Guid.NewGuid() };
            Fill(item, req);
            // The app may send it again after losing the connection.
            if (await uow.Upkeep.AnyAsync(i => i.Id == item.Id, ct)) return Results.Ok(new { item.Id });
            if ((await uow.Upkeep.GetAllAsync(ct)).Count >= MaxItems)
                throw new ConflictException($"Se pueden anotar hasta {MaxItems} mantenimientos y vencimientos.");
            await uow.Upkeep.AddAsync(item, ct);
            await uow.SaveChangesAsync(ct);
            return Results.Created($"/api/upkeep/{item.Id}", new { item.Id });
        });

        upkeep.MapPut("/{id:guid}", (Guid id, UpkeepRequest req, IUnitOfWork uow, CancellationToken ct) => uow.InTransactionAsync(async () =>
        {
            var item = await uow.Upkeep.LockAsync(id, ct);
            if (item is null) return Results.NotFound();
            // A form opened before someone marked it as done has the old date, and must not bring it back.
            if (item.LastDoneOn != req.LastDoneOn) throw new ConflictException("Otra persona ya lo cambió. Revísalo y vuelve a intentarlo.");
            Fill(item, req);
            await uow.SaveChangesAsync(ct);
            return Results.NoContent();
        }, ct));

        upkeep.MapPost("/{id:guid}/complete", async (Guid id, CompleteUpkeepRequest req, ISender sender, CancellationToken ct) =>
        {
            await sender.Send(new CompleteUpkeepCommand(id, req.MovementId, req.DueDate, req.LastDoneOn, req.DoneOn, req.NextDueDate, req.Amount, req.AccountId, req.CategoryId), ct);
            return Results.NoContent();
        });

        upkeep.MapDelete("/{id:guid}", (Guid id, IUnitOfWork uow, CancellationToken ct) => PlanningEndpoints.DeleteAsync(uow.Upkeep, id, uow, ct));
    }

    private static void Fill(UpkeepItem item, UpkeepRequest req)
    {
        item.Title = PlanningEndpoints.RequireText(req.Title);
        item.Note = req.Note?.Trim() ?? "";
        if (item.Title.Length > 100 || item.Note.Length > 300) throw new InvalidRequestException("El nombre o la nota es muy larga.");
        item.Kind = Enum.IsDefined(req.Kind) ? req.Kind : throw new InvalidRequestException("El tipo debe ser mantenimiento o vencimiento.");
        item.EveryMonths = req.EveryMonths is >= 0 and <= UpkeepItem.MaxMonths ? req.EveryMonths : throw new InvalidRequestException("Cada cuántos meses se repite no es válido.");
        item.NoticeDays = req.NoticeDays is >= 0 and <= UpkeepItem.MaxNoticeDays ? req.NoticeDays : throw new InvalidRequestException("Los días de anticipación no son válidos.");
        // Only what is already done has no date.
        item.DueDate = req.DueDate ?? (item.LastDoneOn is null ? throw new InvalidRequestException("Falta la fecha.") : null);
    }
}

public record UpkeepRequest(string? Title, UpkeepKind Kind, DateOnly? DueDate, int EveryMonths = 0, int NoticeDays = 0, string? Note = null, Guid? Id = null, DateOnly? LastDoneOn = null);
public record CompleteUpkeepRequest(Guid MovementId, DateOnly? DueDate, DateOnly? LastDoneOn, DateOnly DoneOn, DateOnly? NextDueDate, decimal? Amount = null, Guid? AccountId = null, Guid? CategoryId = null);
public record UpkeepResponse(Guid Id, string Title, UpkeepKind Kind, DateOnly? DueDate, int EveryMonths, int NoticeDays, string Note, DateOnly? LastDoneOn)
{
    public static UpkeepResponse From(UpkeepItem i) => new(i.Id, i.Title, i.Kind, i.DueDate, i.EveryMonths, i.NoticeDays, i.Note, i.LastDoneOn);
}
