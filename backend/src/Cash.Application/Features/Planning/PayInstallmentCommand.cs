using Cash.Application.Features.Transactions;
using Cash.Domain;
using Cash.Domain.Enums;
using Cash.Domain.Interfaces;
using MediatR;

namespace Cash.Application.Features.Planning;

public record PayInstallmentCommand(Guid InstallmentId, Guid AccountId, Guid CategoryId) : IRequest<Guid>;

public class PayInstallmentCommandHandler(IUnitOfWork unitOfWork, Ledger ledger) : IRequestHandler<PayInstallmentCommand, Guid>
{
    public Task<Guid> Handle(PayInstallmentCommand request, CancellationToken ct) => unitOfWork.InTransactionAsync(async () =>
    {
        var item = await unitOfWork.Installments.GetByIdAsync(request.InstallmentId, ct) ?? throw new KeyNotFoundException("El diferido no existe.");
        if (item.PaidInstallments >= item.TotalInstallments) throw new ConflictException("Este diferido ya está pagado por completo.");

        var number = item.PaidInstallments + 1;
        var transaction = await ledger.RecordAsync(request.AccountId, request.CategoryId, item.NextQuota, TransactionType.Expense,
            $"{item.Description} (cuota {number}/{item.TotalInstallments})", installmentId: item.Id, ct: ct);
        if (!await unitOfWork.Installments.TryChangePaidAsync(item.Id, item.PaidInstallments, 1, transaction.Amount, ct))
            throw new ConflictException("Otra persona registró esta cuota al mismo tiempo.");
        return transaction.Id;
    }, ct);
}
