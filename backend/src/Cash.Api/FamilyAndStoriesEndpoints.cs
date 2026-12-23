using System.Security.Claims;
using System.Security.Cryptography;
using Cash.Domain;
using Cash.Domain.Entities;
using Cash.Domain.Interfaces;

namespace Cash.Api;

public static class FamilyAndStoriesEndpoints
{
    private static readonly List<StoryTip> _globalStories =
    [
        new StoryTip
        {
            Tag = "TIP OFICIAL CASH • 5 SEG",
            Title = "La Regla de las 24 Horas",
            Body = "Antes de hacer una compra no planificada mayor a $30, espera 24 horas. El 70% de las veces el impulso desaparece.",
            ActionTip = "Aplica esta pausa hoy antes de comprar por impulso."
        }
    ];

    public static void MapFamilyAndStoriesEndpoints(this IEndpointRouteBuilder app)
    {
        var api = app.MapGroup("/api");

        api.MapGet("/stories", () => Results.Ok(_globalStories.OrderByDescending(s => s.CreatedAt)));

        api.MapPost("/stories", (CreateStoryRequest req, ClaimsPrincipal user) =>
        {
            var role = user.FindFirstValue(ClaimTypes.Role) ?? "";
            if (!string.Equals(role, "SuperAdmin", StringComparison.OrdinalIgnoreCase))
                return Results.Problem("Solo el Administrador/Desarrollador puede publicar historias.", statusCode: 403);

            var story = new StoryTip
            {
                Title = req.Title.Trim(),
                Body = req.Body.Trim(),
                ActionTip = req.ActionTip.Trim(),
                ThemeKey = req.ThemeKey
            };
            _globalStories.Add(story);
            return Results.Created($"/api/stories/{story.Id}", story);
        }).RequireAuthorization();

        var family = api.MapGroup("/family").RequireAuthorization();

        family.MapGet("", async (IUnitOfWork uow, ICurrentUser user, CancellationToken ct) =>
        {
            var household = await CurrentHouseholdAsync(uow, user, ct);
            var members = await uow.Users.FindAsync(u => u.HouseholdId == household.Id, ct);
            var isOwner = household.OwnerId == user.UserId;
            var pending = isOwner ? await PendingInvitationsAsync(uow, ct) : [];
            return Results.Ok(new
            {
                household.Name,
                isOwner,
                members = members.OrderBy(m => m.CreatedAt).Select(m => new { m.Id, m.FullName, m.Email, isOwner = m.Id == household.OwnerId }),
                pendingInvitations = pending.Select(InvitationResponse.From)
            });
        });

        family.MapPost("/invitations", async (SendInvitationRequest req, IUnitOfWork uow, ICurrentUser user, CancellationToken ct) =>
        {
            var household = await CurrentHouseholdAsync(uow, user, ct);
            if (household.OwnerId != user.UserId)
                return Results.Problem("Solo quien creó el hogar puede invitar.", statusCode: 403);

            var email = (req.InvitedEmail ?? "").Trim().ToLowerInvariant();
            if (!email.Contains('@')) throw new InvalidRequestException("Ingresa un correo electrónico válido.");
            var members = await uow.Users.FindAsync(u => u.HouseholdId == household.Id, ct);
            var pending = await PendingInvitationsAsync(uow, ct);
            if (members.Any(m => m.Email == email) || pending.Any(i => i.InvitedEmail == email))
                throw new ConflictException("Esa persona ya pertenece al hogar o ya tiene una invitación.");
            if (members.Count + pending.Count >= Household.MaxMembers)
                throw new ConflictException($"Un hogar admite hasta {Household.MaxMembers} personas.");

            var invitation = new HouseholdInvitation
            {
                InvitedName = PlanningEndpoints.RequireText(req.InvitedName),
                InvitedEmail = email,
                InvitationToken = Convert.ToHexString(RandomNumberGenerator.GetBytes(32))
            };
            await uow.Invitations.AddAsync(invitation, ct);
            await uow.SaveChangesAsync(ct);
            return Results.Ok(InvitationResponse.From(invitation));
        });

        family.MapDelete("/invitations/{id:guid}", async (Guid id, IUnitOfWork uow, ICurrentUser user, CancellationToken ct) =>
        {
            var household = await CurrentHouseholdAsync(uow, user, ct);
            if (household.OwnerId != user.UserId)
                return Results.Problem("Solo quien creó el hogar puede cancelar invitaciones.", statusCode: 403);
            var invitation = await uow.Invitations.GetByIdAsync(id, ct);
            if (invitation is null || invitation.Status != "Pending") return Results.NotFound();
            uow.Invitations.Delete(invitation);
            await uow.SaveChangesAsync(ct);
            return Results.NoContent();
        });
    }

    private static async Task<Household> CurrentHouseholdAsync(IUnitOfWork uow, ICurrentUser user, CancellationToken ct) =>
        await uow.Households.GetByIdAsync(user.HouseholdId ?? Guid.Empty, ct) ?? throw new KeyNotFoundException("El hogar no existe.");

    private static Task<IReadOnlyList<HouseholdInvitation>> PendingInvitationsAsync(IUnitOfWork uow, CancellationToken ct)
    {
        var now = DateTime.UtcNow;
        return uow.Invitations.FindAsync(i => i.Status == "Pending" && i.ExpiresAt > now, ct);
    }
}

public record CreateStoryRequest(string Title, string Body, string ActionTip, string ThemeKey = "salvia");
public record SendInvitationRequest(string? InvitedName, string? InvitedEmail);
public record InvitationResponse(Guid Id, string InvitedName, string InvitedEmail, string InvitationToken, DateTime ExpiresAt)
{
    public static InvitationResponse From(HouseholdInvitation i) => new(i.Id, i.InvitedName, i.InvitedEmail, i.InvitationToken, i.ExpiresAt);
}
