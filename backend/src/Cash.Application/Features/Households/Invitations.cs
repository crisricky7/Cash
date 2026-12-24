using Cash.Domain;
using Cash.Domain.Entities;
using Cash.Domain.Interfaces;

namespace Cash.Application.Features.Households;

public static class Invitations
{
    /// <summary>Puts the person in the household that invited them. Call it inside a database transaction.</summary>
    public static async Task AcceptAsync(User user, string? token, IUnitOfWork uow, CancellationToken ct)
    {
        var invitation = await uow.Invitations.GetByTokenAsync((token ?? "").Trim(), ct);
        if (invitation is null || invitation.Status != "Pending" || invitation.ExpiresAt <= DateTime.UtcNow || invitation.InvitedEmail != user.Email)
            throw new InvalidRequestException("La invitación no es válida, ya se usó, caducó o es para otro correo.");

        await uow.Households.LockAsync(invitation.HouseholdId, ct);
        var members = await uow.Users.FindAsync(u => u.HouseholdId == invitation.HouseholdId, ct);
        if (members.Count >= Household.MaxMembers) throw new ConflictException($"Un hogar admite hasta {Household.MaxMembers} personas.");

        invitation.Status = "Accepted";
        invitation.AcceptedAt = DateTime.UtcNow;
        user.HouseholdId = invitation.HouseholdId;
    }
}
