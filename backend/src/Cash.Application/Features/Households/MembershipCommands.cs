using Cash.Application.DTOs;
using Cash.Domain;
using Cash.Domain.Entities;
using Cash.Domain.Interfaces;
using MediatR;

namespace Cash.Application.Features.Households;

/// <summary>
/// Takes a person out of the household. Their movements stay. They keep their account, with a new household of their own.
/// The owner can take out anyone else, and anyone except the owner can leave.
/// </summary>
public record RemoveMemberCommand(Guid UserId) : IRequest<AuthResponseDto?>;

public class RemoveMemberCommandHandler(IUnitOfWork unitOfWork, ICurrentUser currentUser, IJwtProvider jwtProvider)
    : IRequestHandler<RemoveMemberCommand, AuthResponseDto?>
{
    /// <returns>A new session when the person leaves on their own, because the old one stops working.</returns>
    public Task<AuthResponseDto?> Handle(RemoveMemberCommand request, CancellationToken ct) => unitOfWork.InTransactionAsync(async () =>
    {
        var household = await unitOfWork.Households.LockAsync(currentUser.HouseholdId ?? Guid.Empty, ct) ?? throw new KeyNotFoundException("El hogar no existe.");
        var leaving = request.UserId == currentUser.UserId;
        if (!leaving && household.OwnerId != currentUser.UserId) throw new ForbiddenException("Solo quien es titular del hogar puede quitar a otras personas.");
        if (request.UserId == household.OwnerId) throw new ConflictException("Quien es titular del hogar no puede salir de él. Primero pasa la titularidad a otra persona.");

        var user = await unitOfWork.Users.GetByIdAsync(request.UserId, ct);
        if (user is null || user.HouseholdId != household.Id) throw new KeyNotFoundException("Esa persona ya no está en el hogar.");

        await HouseholdDefaults.CreateForAsync(user, unitOfWork, ct);
        user.SessionVersion++;
        await unitOfWork.SaveChangesAsync(ct);
        return leaving ? AuthResponseDto.For(user, jwtProvider) : null;
    }, ct);
}

/// <summary>
/// The owner makes someone else the owner, and stays as a member. It needs the password, because the new owner can
/// take the previous one out and create a recovery code for them.
/// </summary>
public record ChangeOwnerCommand(Guid UserId, string? Password) : IRequest;

public class ChangeOwnerCommandHandler(IUnitOfWork unitOfWork, ICurrentUser currentUser, IJwtProvider jwtProvider)
    : IRequestHandler<ChangeOwnerCommand>
{
    public Task Handle(ChangeOwnerCommand request, CancellationToken ct) => unitOfWork.InTransactionAsync(async () =>
    {
        // Locked, so the new owner cannot leave or be taken out at the same time.
        var locked = await unitOfWork.Households.LockAsync(currentUser.HouseholdId ?? Guid.Empty, ct) ?? throw new KeyNotFoundException("El hogar no existe.");
        if (locked.OwnerId != currentUser.UserId) throw new ForbiddenException("Solo quien es titular del hogar puede pasar la titularidad.");
        var owner = await unitOfWork.Users.GetByIdAsync(locked.OwnerId, ct) ?? throw new KeyNotFoundException("La cuenta no existe.");
        if (!jwtProvider.VerifyPassword(request.Password ?? "", owner.PasswordHash))
            throw new InvalidRequestException("La contraseña no es correcta.");
        if (!await unitOfWork.Users.AnyAsync(u => u.Id == request.UserId && u.HouseholdId == locked.Id, ct))
            throw new KeyNotFoundException("Esa persona ya no está en el hogar.");

        var household = await unitOfWork.Households.GetByIdAsync(locked.Id, ct) ?? throw new KeyNotFoundException("El hogar no existe.");
        household.OwnerId = request.UserId;
        await unitOfWork.SaveChangesAsync(ct);
        return true;
    }, ct);
}

/// <summary>
/// Deletes the account of the person who is signed in, who confirms it with the password. When nobody else is in the
/// household, everything it holds is deleted too. Otherwise their movements stay, with their name.
/// </summary>
public record DeleteAccountCommand(string? Password) : IRequest;

public class DeleteAccountCommandHandler(IUnitOfWork unitOfWork, ICurrentUser currentUser, IJwtProvider jwtProvider)
    : IRequestHandler<DeleteAccountCommand>
{
    public Task Handle(DeleteAccountCommand request, CancellationToken ct) => unitOfWork.InTransactionAsync(async () =>
    {
        // Locked, so nobody joins it at the same time.
        var household = await unitOfWork.Households.LockAsync(currentUser.HouseholdId ?? Guid.Empty, ct) ?? throw new KeyNotFoundException("El hogar no existe.");
        var user = await unitOfWork.Users.GetByIdAsync(currentUser.UserId ?? Guid.Empty, ct) ?? throw new KeyNotFoundException("La cuenta no existe.");
        if (!jwtProvider.VerifyPassword(request.Password ?? "", user.PasswordHash))
            throw new InvalidRequestException("La contraseña no es correcta.");
        var isAlone = !await unitOfWork.Users.AnyAsync(u => u.HouseholdId == household.Id && u.Id != user.Id, ct);
        if (!isAlone && household.OwnerId == user.Id)
            throw new ConflictException("Hay más personas en tu hogar. Primero pasa la titularidad a una de ellas.");

        await unitOfWork.Invitations.DeleteUsedAsync(user.Email, ct);
        unitOfWork.Users.Delete(user);
        await unitOfWork.SaveChangesAsync(ct);
        if (isAlone)
        {
            unitOfWork.Households.Delete(household);
            await unitOfWork.SaveChangesAsync(ct);
        }
        return true;
    }, ct);
}

/// <summary>Someone who already has an account accepts an invitation. Their own household must be empty, because it is deleted.</summary>
public record JoinHouseholdCommand(string? InvitationToken) : IRequest<AuthResponseDto>;

public class JoinHouseholdCommandHandler(IUnitOfWork unitOfWork, ICurrentUser currentUser, IJwtProvider jwtProvider)
    : IRequestHandler<JoinHouseholdCommand, AuthResponseDto>
{
    public Task<AuthResponseDto> Handle(JoinHouseholdCommand request, CancellationToken ct) => unitOfWork.InTransactionAsync(async () =>
    {
        var user = await unitOfWork.Users.GetByIdAsync(currentUser.UserId ?? Guid.Empty, ct) ?? throw new KeyNotFoundException("La cuenta no existe.");
        // Locked, so nothing can be added to it between the check and the deletion.
        var previous = await unitOfWork.Households.LockAsync(user.HouseholdId, ct) ?? throw new KeyNotFoundException("El hogar no existe.");
        if (await unitOfWork.Users.AnyAsync(u => u.HouseholdId == previous.Id && u.Id != user.Id, ct))
            throw new ConflictException("Tu hogar tiene más personas, así que no puedes cambiarte a otro.");
        if (await HouseholdContents.HasDataAsync(unitOfWork, ct) || await HouseholdContents.HasCustomCatalogsAsync(unitOfWork, ct))
            throw new ConflictException("Tu hogar ya tiene datos y se perderían al cambiarte a otro.");

        await Invitations.AcceptAsync(user, request.InvitationToken, unitOfWork, ct);
        user.SessionVersion++;
        await unitOfWork.SaveChangesAsync(ct);
        unitOfWork.Households.Delete(previous);
        await unitOfWork.SaveChangesAsync(ct);
        return AuthResponseDto.For(user, jwtProvider);
    }, ct);
}

/// <summary>The owner creates a recovery code for someone who lost theirs. Returns the code.</summary>
public record HelpMemberCommand(Guid UserId) : IRequest<string>;

public class HelpMemberCommandHandler(IUnitOfWork unitOfWork, ICurrentUser currentUser)
    : IRequestHandler<HelpMemberCommand, string>
{
    public async Task<string> Handle(HelpMemberCommand request, CancellationToken ct)
    {
        var household = await unitOfWork.Households.GetByIdAsync(currentUser.HouseholdId ?? Guid.Empty, ct) ?? throw new KeyNotFoundException("El hogar no existe.");
        if (household.OwnerId != currentUser.UserId) throw new ForbiddenException("Solo quien es titular del hogar puede ayudar a otra persona a entrar.");
        // Changing your own needs the password. See NewRecoveryCodeCommand.
        if (request.UserId == currentUser.UserId) throw new InvalidRequestException("Crea tu propio código con tu contraseña.");
        var user = await unitOfWork.Users.GetByIdAsync(request.UserId, ct);
        if (user is null || user.HouseholdId != household.Id) throw new KeyNotFoundException("Esa persona ya no está en el hogar.");

        var code = Auth.Passwords.NewRecoveryCode();
        user.RecoveryCodeHash = Auth.Passwords.HashRecoveryCode(code);
        await unitOfWork.SaveChangesAsync(ct);
        return code;
    }
}
