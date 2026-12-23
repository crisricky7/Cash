using Cash.Application.DTOs;
using Cash.Application.Features.Households;
using Cash.Domain;
using Cash.Domain.Entities;
using Cash.Domain.Interfaces;
using MediatR;

namespace Cash.Application.Features.Auth.Commands;

public record LoginCommand(string? Email, string? Password) : IRequest<AuthResponseDto>;

public class LoginCommandHandler(IUnitOfWork unitOfWork, IJwtProvider jwtProvider)
    : IRequestHandler<LoginCommand, AuthResponseDto>
{
    public async Task<AuthResponseDto> Handle(LoginCommand request, CancellationToken cancellationToken)
    {
        var email = (request.Email ?? "").Trim().ToLowerInvariant();
        var users = await unitOfWork.Users.FindAsync(u => u.Email == email, cancellationToken);
        var user = users.FirstOrDefault() ?? throw new UnauthorizedAccessException("Credenciales inválidas.");

        if (!jwtProvider.VerifyPassword(request.Password ?? "", user.PasswordHash))
            throw new UnauthorizedAccessException("Credenciales inválidas.");

        return AuthResponseDto.For(user, jwtProvider);
    }
}

/// <summary>Creates a household with its owner, or joins an existing one when an invitation token is given.</summary>
public record RegisterMemberCommand(string? FullName, string? Email, string? Password, string? InvitationToken = null) : IRequest<AuthResponseDto>;

public class RegisterMemberCommandHandler(IUnitOfWork unitOfWork, IJwtProvider jwtProvider)
    : IRequestHandler<RegisterMemberCommand, AuthResponseDto>
{
    private const int MinPasswordLength = 8;

    public async Task<AuthResponseDto> Handle(RegisterMemberCommand request, CancellationToken cancellationToken)
    {
        var fullName = (request.FullName ?? "").Trim();
        var email = (request.Email ?? "").Trim().ToLowerInvariant();
        if (fullName.Length == 0) throw new InvalidRequestException("Ingresa tu nombre completo.");
        if (!System.Net.Mail.MailAddress.TryCreate(email, out var parsed) || parsed.Address != email)
            throw new InvalidRequestException("Ingresa un correo electrónico válido.");
        if ((request.Password ?? "").Length < MinPasswordLength)
            throw new InvalidRequestException($"La contraseña debe tener al menos {MinPasswordLength} caracteres.");

        if (await unitOfWork.Users.AnyAsync(u => u.Email == email, cancellationToken))
            throw new ConflictException("El correo ya está registrado.");

        var user = new User { FullName = fullName, Email = email, PasswordHash = jwtProvider.HashPassword(request.Password!) };

        await unitOfWork.InTransactionAsync(async () =>
        {
            if (string.IsNullOrWhiteSpace(request.InvitationToken)) await CreateHouseholdAsync(user, cancellationToken);
            else await JoinHouseholdAsync(user, request.InvitationToken, cancellationToken);
            return true;
        }, cancellationToken);

        return AuthResponseDto.For(user, jwtProvider);
    }

    private async Task CreateHouseholdAsync(User user, CancellationToken ct)
    {
        var household = new Household { Name = $"Hogar de {user.FullName}", OwnerId = user.Id };
        user.HouseholdId = household.Id;
        await unitOfWork.Households.AddAsync(household, ct);
        await unitOfWork.Users.AddAsync(user, ct);
        foreach (var account in HouseholdDefaults.Accounts(household.Id)) await unitOfWork.Accounts.AddAsync(account, ct);
        foreach (var category in HouseholdDefaults.Categories(household.Id)) await unitOfWork.Categories.AddAsync(category, ct);
        await unitOfWork.SaveChangesAsync(ct);
    }

    private async Task JoinHouseholdAsync(User user, string token, CancellationToken ct)
    {
        var invitation = await unitOfWork.Invitations.GetByTokenAsync(token.Trim(), ct);
        if (invitation is null || invitation.Status != "Pending" || invitation.ExpiresAt <= DateTime.UtcNow || invitation.InvitedEmail != user.Email)
            throw new InvalidRequestException("La invitación no es válida, ya se usó, caducó o es para otro correo.");

        await unitOfWork.Households.LockAsync(invitation.HouseholdId, ct);
        var members = await unitOfWork.Users.FindAsync(u => u.HouseholdId == invitation.HouseholdId, ct);
        if (members.Count >= Household.MaxMembers) throw new ConflictException($"Un hogar admite hasta {Household.MaxMembers} personas.");

        invitation.Status = "Accepted";
        invitation.AcceptedAt = DateTime.UtcNow;
        user.HouseholdId = invitation.HouseholdId;
        await unitOfWork.Users.AddAsync(user, ct);
        await unitOfWork.SaveChangesAsync(ct);
    }
}
