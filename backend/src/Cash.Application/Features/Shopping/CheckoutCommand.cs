using Cash.Application.Features.Transactions;
using Cash.Domain;
using Cash.Domain.Enums;
using Cash.Domain.Interfaces;
using MediatR;

namespace Cash.Application.Features.Shopping;

/// <summary>Records one expense for the items bought and takes them off the list. The pantry has enough of them again. Sending the same <paramref name="Id"/> again changes nothing.</summary>
public record CheckoutCommand(Guid Id, Guid AccountId, Guid CategoryId, decimal Amount, string? Description, IReadOnlyList<Guid>? ItemIds) : IRequest<Guid>;

public class CheckoutCommandHandler(IUnitOfWork unitOfWork, Ledger ledger) : IRequestHandler<CheckoutCommand, Guid>
{
    public Task<Guid> Handle(CheckoutCommand request, CancellationToken ct) => unitOfWork.InTransactionAsync(async () =>
    {
        if (request.Id == Guid.Empty) throw new InvalidRequestException("Falta el identificador de la compra.");
        var ids = (request.ItemIds ?? []).ToHashSet();
        if (ids.Count == 0) throw new InvalidRequestException("Marca lo que compraste.");
        if (await unitOfWork.Transactions.AnyAsync(t => t.Id == request.Id, ct)) return request.Id;

        // Two people paying for the same items must not record two expenses.
        if (await unitOfWork.Shopping.MarkBoughtAsync(ids, DateTime.UtcNow, ct) != ids.Count)
        {
            // The first attempt of this same purchase may have finished while this one waited.
            if (await unitOfWork.Transactions.AnyAsync(t => t.Id == request.Id, ct)) return request.Id;
            throw new ConflictException("Otra persona cambió la lista. Revísala y vuelve a intentarlo.");
        }
        await unitOfWork.Pantry.RestockAsync(ids, ct);
        var description = string.IsNullOrWhiteSpace(request.Description) ? "Compras" : request.Description;
        await ledger.RecordAsync(request.AccountId, request.CategoryId, request.Amount, TransactionType.Expense, description, id: request.Id, ct: ct);
        return request.Id;
    }, ct);
}
