using Cash.Application.DTOs;
using Cash.Domain;
using Cash.Domain.Interfaces;
using MediatR;

namespace Cash.Application.Features.Auth.Commands;

/// <summary>Changes a forgotten password. The code works once: the answer brings the next one, and other sessions close.</summary>
public record ResetPasswordCommand(string? Email, string? RecoveryCode, string? NewPassword) : IRequest<AuthResponseDto>;

public class ResetPasswordCommandHandler(IUnitOfWork unitOfWork, IJwtProvider jwtProvider)
    : IRequestHandler<ResetPasswordCommand, AuthResponseDto>
{
    public async Task<AuthResponseDto> Handle(ResetPasswordCommand request, CancellationToken ct)
    {
        Passwords.RequireValid(request.NewPassword);
        var email = (request.Email ?? "").Trim().ToLowerInvariant();
        var found = (await unitOfWork.Users.FindAsync(u => u.Email == email, ct)).FirstOrDefault();
        var user = found is null ? null : await unitOfWork.Users.GetByIdAsync(found.Id, ct);
        // The same answer for an unknown email, so it does not reveal who has an account.
        if (user is null || !Passwords.VerifyRecoveryCode(request.RecoveryCode, user.RecoveryCodeHash))
            throw new InvalidRequestException("El correo o el código de recuperación no es correcto.");

        var nextCode = Passwords.NewRecoveryCode();
        user.PasswordHash = jwtProvider.HashPassword(request.NewPassword!);
        user.RecoveryCodeHash = Passwords.HashRecoveryCode(nextCode);
        user.SessionVersion++;
        await unitOfWork.SaveChangesAsync(ct);
        return AuthResponseDto.For(user, jwtProvider, nextCode);
    }
}

/// <summary>Replaces the recovery code of the person who is signed in, who confirms it with the password.</summary>
public record NewRecoveryCodeCommand(string? Password) : IRequest<string>;

public class NewRecoveryCodeCommandHandler(IUnitOfWork unitOfWork, ICurrentUser currentUser, IJwtProvider jwtProvider)
    : IRequestHandler<NewRecoveryCodeCommand, string>
{
    public async Task<string> Handle(NewRecoveryCodeCommand request, CancellationToken ct)
    {
        var user = await unitOfWork.Users.GetByIdAsync(currentUser.UserId ?? Guid.Empty, ct) ?? throw new KeyNotFoundException("La cuenta no existe.");
        if (!jwtProvider.VerifyPassword(request.Password ?? "", user.PasswordHash))
            throw new InvalidRequestException("La contraseña no es correcta.");

        var code = Passwords.NewRecoveryCode();
        user.RecoveryCodeHash = Passwords.HashRecoveryCode(code);
        await unitOfWork.SaveChangesAsync(ct);
        return code;
    }
}
