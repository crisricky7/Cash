using Cash.Application.Features.Chores;
using Cash.Domain;
using Cash.Domain.Entities;
using Cash.Domain.Interfaces;
using MediatR;

namespace Cash.Api;

/// <summary>Chores that children do to earn screen time. Children's devices only reach /api/child.</summary>
public static class ChoresEndpoints
{
    public const string ChildPolicy = "Child";
    private const int MaxChildren = 12;

    public static void MapChoresEndpoints(this IEndpointRouteBuilder app)
    {
        var children = app.MapGroup("/api/children").RequireAuthorization();

        children.MapGet("", async (ScreenTime screenTime, CancellationToken ct) => Results.Ok(await screenTime.GetAsync(null, ct)));

        children.MapPost("", async (ChildRequest req, IUnitOfWork uow, ICurrentUser user, CancellationToken ct) => await uow.InTransactionAsync(async () =>
        {
            await uow.Households.LockAsync(user.HouseholdId ?? Guid.Empty, ct);
            var name = await FreeNameAsync(uow, req.Name, null, ct);
            if ((await uow.Children.GetAllAsync(ct)).Count >= MaxChildren) throw new ConflictException($"Un hogar admite hasta {MaxChildren} hijos o hijas.");
            var child = new Child { Name = name };
            await uow.Children.AddAsync(child, ct);
            await uow.SaveChangesAsync(ct);
            return Results.Created($"/api/children/{child.Id}", new { child.Id });
        }, ct));

        children.MapPut("/{id:guid}", async (Guid id, ChildRequest req, IUnitOfWork uow, CancellationToken ct) =>
        {
            var child = await uow.Children.GetByIdAsync(id, ct);
            if (child is null) return Results.NotFound();
            child.Name = await FreeNameAsync(uow, req.Name, id, ct);
            await uow.SaveChangesAsync(ct);
            return Results.NoContent();
        });

        children.MapDelete("/{id:guid}", (Guid id, IUnitOfWork uow, CancellationToken ct) => PlanningEndpoints.DeleteAsync(uow.Children, id, uow, ct));

        children.MapPost("/{id:guid}/minutes", (Guid id, AdjustMinutesRequest req, ScreenTime screenTime, CancellationToken ct) =>
            NoContentAsync(screenTime.AdjustAsync(id, req.Minutes, req.Reason, ct)));

        children.MapGet("/{id:guid}/weeks", async (Guid id, ScreenTime screenTime, CancellationToken ct) => Results.Ok(await screenTime.GetWeeksAsync(id, ct)));

        children.MapPut("/{id:guid}/limits", (Guid id, LimitsRequest req, ScreenTime screenTime, CancellationToken ct) =>
            NoContentAsync(screenTime.SetLimitsAsync(id, new DayLimits(req.DailyLimitMinutes, req.AllowedFromMinute, req.AllowedToMinute), req.Weekend, ct)));

        children.MapPost("/{id:guid}/timer/start", (Guid id, ScreenTime screenTime, CancellationToken ct) => NoContentAsync(screenTime.StartAsync(id, ct)));
        children.MapPost("/{id:guid}/timer/stop", (Guid id, ScreenTime screenTime, CancellationToken ct) => NoContentAsync(screenTime.StopAsync(id, ct)));

        children.MapPost("/{id:guid}/link-code", async (Guid id, ISender sender, CancellationToken ct) => Results.Ok(await sender.Send(new NewLinkCodeCommand(id), ct)));
        children.MapDelete("/{id:guid}/devices", (Guid id, ISender sender, CancellationToken ct) => NoContentAsync(sender.Send(new UnlinkDevicesCommand(id), ct)));

        var chores = app.MapGroup("/api/chores").RequireAuthorization();

        // One chore for each child, so each one completes their own.
        chores.MapPost("", async (CreateChoreRequest req, IUnitOfWork uow, CancellationToken ct) =>
        {
            var childIds = (req.ChildIds ?? []).Distinct().ToList();
            if (childIds.Count == 0) throw new InvalidRequestException("Elige quién hará la tarea.");
            foreach (var childId in childIds)
            {
                if (await uow.Children.GetByIdAsync(childId, ct) is null) throw new KeyNotFoundException("Ese perfil ya no existe.");
                var chore = new Chore { ChildId = childId };
                Apply(chore, req.Title, req.Minutes, req.Repeat, req.Days);
                await uow.Chores.AddAsync(chore, ct);
            }
            await uow.SaveChangesAsync(ct);
            return Results.NoContent();
        });

        chores.MapPut("/{id:guid}", async (Guid id, EditChoreRequest req, IUnitOfWork uow, CancellationToken ct) =>
        {
            var chore = await uow.Chores.GetByIdAsync(id, ct);
            if (chore is null) return Results.NotFound();
            Apply(chore, req.Title, req.Minutes, req.Repeat, req.Days);
            await uow.SaveChangesAsync(ct);
            return Results.NoContent();
        });

        chores.MapDelete("/{id:guid}", (Guid id, IUnitOfWork uow, CancellationToken ct) => PlanningEndpoints.DeleteAsync(uow.Chores, id, uow, ct));

        chores.MapPost("/{id:guid}/done", (Guid id, ScreenTime screenTime, CancellationToken ct) => NoContentAsync(screenTime.CompleteAsync(id, null, ct)));

        var requests = app.MapGroup("/api/chore-requests").RequireAuthorization();
        requests.MapPost("/{id:guid}/approve", (Guid id, ScreenTime screenTime, CancellationToken ct) => NoContentAsync(screenTime.ReviewAsync(id, true, ct)));
        requests.MapPost("/{id:guid}/reject", (Guid id, ScreenTime screenTime, CancellationToken ct) => NoContentAsync(screenTime.ReviewAsync(id, false, ct)));

        var child = app.MapGroup("/api/child").RequireAuthorization(ChildPolicy);
        child.MapGet("", async (ScreenTime screenTime, ICurrentUser user, CancellationToken ct) => Results.Ok((await screenTime.GetAsync(user.ChildId, ct)).Single()));
        child.MapPost("/chores/{id:guid}/done", (Guid id, ScreenTime screenTime, ICurrentUser user, CancellationToken ct) => NoContentAsync(screenTime.CompleteAsync(id, user.ChildId!.Value, ct)));
        child.MapPost("/timer/start", (ScreenTime screenTime, ICurrentUser user, CancellationToken ct) => NoContentAsync(screenTime.StartAsync(user.ChildId!.Value, ct)));
        child.MapPost("/timer/stop", (ScreenTime screenTime, ICurrentUser user, CancellationToken ct) => NoContentAsync(screenTime.StopAsync(user.ChildId!.Value, ct)));
    }

    private static async Task<IResult> NoContentAsync(Task change)
    {
        await change;
        return Results.NoContent();
    }

    private static async Task<string> FreeNameAsync(IUnitOfWork uow, string? value, Guid? exceptId, CancellationToken ct)
    {
        var name = PlanningEndpoints.RequireText(value);
        if ((await uow.Children.GetAllAsync(ct)).Any(c => c.Id != exceptId && c.Name.Equals(name, StringComparison.CurrentCultureIgnoreCase)))
            throw new ConflictException("Ya hay un perfil con ese nombre.");
        return name;
    }

    private static void Apply(Chore chore, string? title, int minutes, ChoreRepeat repeat, int days)
    {
        if (minutes is < 1 or > ScreenTime.MaxChoreMinutes) throw new InvalidRequestException($"Los minutos deben estar entre 1 y {ScreenTime.MaxChoreMinutes}.");
        if (!Enum.IsDefined(repeat)) throw new InvalidRequestException("La repetición no es válida.");
        if (days is < 1 or > Chore.EveryDay) throw new InvalidRequestException("Elige al menos un día.");
        chore.Title = PlanningEndpoints.RequireText(title);
        chore.Minutes = minutes;
        chore.Repeat = repeat;
        chore.Days = repeat == ChoreRepeat.Daily ? days : Chore.EveryDay;
    }
}

public record ChildRequest(string? Name);
public record AdjustMinutesRequest(int Minutes, string? Reason = null);
/// <summary>Hours are minutes since midnight. A missing value removes that limit. Without a weekend, the same limits apply every day.</summary>
public record LimitsRequest(int? DailyLimitMinutes = null, int? AllowedFromMinute = null, int? AllowedToMinute = null, DayLimits? Weekend = null);
public record CreateChoreRequest(IReadOnlyList<Guid>? ChildIds, string? Title, int Minutes, ChoreRepeat Repeat = ChoreRepeat.Once, int Days = Chore.EveryDay);
public record EditChoreRequest(string? Title, int Minutes, ChoreRepeat Repeat, int Days = Chore.EveryDay);
