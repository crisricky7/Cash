using Cash.Application.Features.Auth;
using Cash.Domain;
using Cash.Domain.Interfaces;
using MediatR;

namespace Cash.Application.Features.Chores;

public record LinkCodeDto(string Code, DateTime ExpiresAt);

/// <summary>An adult creates a code that links a device to a child.</summary>
public record NewLinkCodeCommand(Guid ChildId) : IRequest<LinkCodeDto>;

public class NewLinkCodeCommandHandler(IUnitOfWork unitOfWork, TimeProvider clock) : IRequestHandler<NewLinkCodeCommand, LinkCodeDto>
{
    public async Task<LinkCodeDto> Handle(NewLinkCodeCommand request, CancellationToken ct)
    {
        var child = await unitOfWork.Children.GetByIdAsync(request.ChildId, ct) ?? throw new KeyNotFoundException("Ese perfil ya no existe.");
        var code = Passwords.NewLinkCode();
        child.LinkCodeHash = Passwords.HashRecoveryCode(code);
        child.LinkCodeExpiresAt = clock.GetUtcNow().UtcDateTime.AddMinutes(15);
        await unitOfWork.SaveChangesAsync(ct);
        return new(code, child.LinkCodeExpiresAt.Value);
    }
}

public record ChildSessionDto(Guid ChildId, string Name, string Token);

/// <summary>Opens a session that only reaches the child's own chores and minutes.</summary>
public record LinkDeviceCommand(string? Code) : IRequest<ChildSessionDto>;

public class LinkDeviceCommandHandler(IUnitOfWork unitOfWork, IJwtProvider jwtProvider, TimeProvider clock) : IRequestHandler<LinkDeviceCommand, ChildSessionDto>
{
    public Task<ChildSessionDto> Handle(LinkDeviceCommand request, CancellationToken ct) => unitOfWork.InTransactionAsync(async () =>
    {
        var child = await unitOfWork.Children.LockByLinkCodeAsync(Passwords.HashRecoveryCode(request.Code ?? ""), ct);
        if (child is null || child.LinkCodeExpiresAt <= clock.GetUtcNow().UtcDateTime)
            throw new InvalidRequestException("El código no es correcto, ya se usó o venció. Pide otro.");
        child.LinkCodeHash = null;
        child.LinkCodeExpiresAt = null;
        child.HasLinkedDevice = true;
        await unitOfWork.SaveChangesAsync(ct);
        return new ChildSessionDto(child.Id, child.Name, jwtProvider.GenerateToken(child));
    }, ct);
}

/// <summary>Closes the session of every device linked to a child.</summary>
public record UnlinkDevicesCommand(Guid ChildId) : IRequest;

public class UnlinkDevicesCommandHandler(IUnitOfWork unitOfWork) : IRequestHandler<UnlinkDevicesCommand>
{
    public Task Handle(UnlinkDevicesCommand request, CancellationToken ct) => unitOfWork.InTransactionAsync(async () =>
    {
        // Locked, so a device that is being linked right now does not stay linked.
        var child = await unitOfWork.Children.LockAsync(request.ChildId, ct) ?? throw new KeyNotFoundException("Ese perfil ya no existe.");
        child.SessionVersion++;
        child.HasLinkedDevice = false;
        child.LinkCodeHash = null;
        child.LinkCodeExpiresAt = null;
        await unitOfWork.SaveChangesAsync(ct);
        return true;
    }, ct);
}
