using System.Security.Cryptography;
using Cash.Application.Features.Households;
using Cash.Domain;
using Cash.Domain.Entities;
using Cash.Domain.Interfaces;
using MediatR;

namespace Cash.Api;

public static class FamilyEndpoints
{
    public static void MapFamilyEndpoints(this IEndpointRouteBuilder app)
    {
        var family = app.MapGroup("/api/family").RequireAuthorization();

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
                maxMembers = Household.MaxMembers,
                members = members.OrderBy(m => m.CreatedAt).Select(m => new { m.Id, m.FullName, m.Email, isOwner = m.Id == household.OwnerId }),
                pendingInvitations = pending.Select(InvitationResponse.From)
            });
        });

        family.MapPost("/invitations", async (SendInvitationRequest req, IUnitOfWork uow, ICurrentUser user, CancellationToken ct) => await uow.InTransactionAsync(async () =>
        {
            // Locked, so simultaneous invitations cannot exceed the limit.
            var household = await uow.Households.LockAsync(user.HouseholdId ?? Guid.Empty, ct) ?? throw new KeyNotFoundException("El hogar no existe.");
            if (household.OwnerId != user.UserId)
                return Results.Problem("Solo quien es titular del hogar puede invitar.", statusCode: 403);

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
        }, ct));

        family.MapDelete("/invitations/{id:guid}", async (Guid id, IUnitOfWork uow, ICurrentUser user, CancellationToken ct) =>
        {
            var household = await CurrentHouseholdAsync(uow, user, ct);
            if (household.OwnerId != user.UserId)
                return Results.Problem("Solo quien es titular del hogar puede cancelar invitaciones.", statusCode: 403);
            var invitation = await uow.Invitations.GetByIdAsync(id, ct);
            if (invitation is null || invitation.Status != "Pending") return Results.NotFound();
            uow.Invitations.Delete(invitation);
            await uow.SaveChangesAsync(ct);
            return Results.NoContent();
        });

        family.MapDelete("/members/{id:guid}", async (Guid id, ISender sender, CancellationToken ct) =>
            await sender.Send(new RemoveMemberCommand(id), ct) is { } session ? Results.Ok(session) : Results.NoContent());

        family.MapPost("/members/{id:guid}/recovery-code", async (Guid id, ISender sender, CancellationToken ct) =>
            Results.Ok(new { recoveryCode = await sender.Send(new HelpMemberCommand(id), ct) }));

        family.MapPost("/join", async (JoinHouseholdCommand cmd, ISender sender, CancellationToken ct) => Results.Ok(await sender.Send(cmd, ct)));
    }

    private static async Task<Household> CurrentHouseholdAsync(IUnitOfWork uow, ICurrentUser user, CancellationToken ct) =>
        await uow.Households.GetByIdAsync(user.HouseholdId ?? Guid.Empty, ct) ?? throw new KeyNotFoundException("El hogar no existe.");

    private static Task<IReadOnlyList<HouseholdInvitation>> PendingInvitationsAsync(IUnitOfWork uow, CancellationToken ct)
    {
        var now = DateTime.UtcNow;
        return uow.Invitations.FindAsync(i => i.Status == "Pending" && i.ExpiresAt > now, ct);
    }
}

public record SendInvitationRequest(string? InvitedName, string? InvitedEmail);
public record InvitationResponse(Guid Id, string InvitedName, string InvitedEmail, string InvitationToken, DateTime ExpiresAt)
{
    public static InvitationResponse From(HouseholdInvitation i) => new(i.Id, i.InvitedName, i.InvitedEmail, i.InvitationToken, i.ExpiresAt);
}
