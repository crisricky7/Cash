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
    public async Task<AuthResponseDto> Handle(RegisterMemberCommand request, CancellationToken cancellationToken)
    {
        var fullName = (request.FullName ?? "").Trim();
        var email = (request.Email ?? "").Trim().ToLowerInvariant();
        if (fullName.Length == 0) throw new InvalidRequestException("Ingresa tu nombre completo.");
        if (!System.Net.Mail.MailAddress.TryCreate(email, out var parsed) || parsed.Address != email)
            throw new InvalidRequestException("Ingresa un correo electrónico válido.");
        Passwords.RequireValid(request.Password);

        if (await unitOfWork.Users.AnyAsync(u => u.Email == email, cancellationToken))
            throw new ConflictException(string.IsNullOrWhiteSpace(request.InvitationToken)
                ? "El correo ya está registrado."
                : "El correo ya está registrado. Entra con tu cuenta y usa la invitación en la pestaña Familia.");

        var recoveryCode = Passwords.NewRecoveryCode();
        var user = new User
        {
            FullName = fullName,
            Email = email,
            PasswordHash = jwtProvider.HashPassword(request.Password!),
            RecoveryCodeHash = Passwords.HashRecoveryCode(recoveryCode)
        };

        await unitOfWork.InTransactionAsync(async () =>
        {
            if (string.IsNullOrWhiteSpace(request.InvitationToken)) await CreateHouseholdAsync(user, cancellationToken);
            else await JoinHouseholdAsync(user, request.InvitationToken, cancellationToken);
            return true;
        }, cancellationToken);

        return AuthResponseDto.For(user, jwtProvider, recoveryCode);
    }

    private async Task CreateHouseholdAsync(User user, CancellationToken ct)
    {
        await HouseholdDefaults.CreateForAsync(user, unitOfWork, ct);
        await unitOfWork.Users.AddAsync(user, ct);
        await unitOfWork.SaveChangesAsync(ct);
    }

    private async Task JoinHouseholdAsync(User user, string token, CancellationToken ct)
    {
        await Invitations.AcceptAsync(user, token, unitOfWork, ct);
        await unitOfWork.Users.AddAsync(user, ct);
        await unitOfWork.SaveChangesAsync(ct);
    }
}
