using Cash.Application.Features.Planning;
using Cash.Domain.Enums;
using Cash.Domain.Interfaces;
using MediatR;

namespace Cash.Application.Features.Transactions.Commands;

/// <param name="BillId">The recurring bill that this movement pays. It is recorded anyway if someone already paid the bill or deleted it.</param>
public record CreateTransactionCommand(Guid AccountId, Guid CategoryId, decimal Amount, TransactionType Type, string? Description, DateTimeOffset? Date, Guid? Id = null, Guid? BillId = null) : IRequest<Guid>;

public class CreateTransactionCommandHandler(IUnitOfWork unitOfWork, Ledger ledger, BillPayments payments) : IRequestHandler<CreateTransactionCommand, Guid>
{
    public Task<Guid> Handle(CreateTransactionCommand request, CancellationToken ct) =>
        unitOfWork.InTransactionAsync(async () =>
        {
            var transaction = await ledger.RecordAsync(request.AccountId, request.CategoryId, request.Amount, request.Type, request.Description, request.Date?.UtcDateTime, id: request.Id, ct: ct);
            if (request.BillId is { } billId) await payments.TryLinkAsync(billId, transaction, ct);
            return transaction.Id;
        }, ct);
}

public record UpdateTransactionCommand(Guid Id, Guid AccountId, Guid? CategoryId, Guid? DestinationAccountId, decimal Amount, string? Description, DateTimeOffset Date) : IRequest;

public class UpdateTransactionCommandHandler(IUnitOfWork unitOfWork, Ledger ledger) : IRequestHandler<UpdateTransactionCommand>
{
    public Task Handle(UpdateTransactionCommand request, CancellationToken ct) =>
        unitOfWork.InTransactionAsync(async () =>
        {
            await ledger.UpdateAsync(request.Id, request.AccountId, request.CategoryId, request.DestinationAccountId, request.Amount, request.Description, request.Date.UtcDateTime, ct);
            return true;
        }, ct);
}

public record DeleteTransactionCommand(Guid Id) : IRequest;

public class DeleteTransactionCommandHandler(IUnitOfWork unitOfWork, Ledger ledger) : IRequestHandler<DeleteTransactionCommand>
{
    public Task Handle(DeleteTransactionCommand request, CancellationToken ct) =>
        unitOfWork.InTransactionAsync(async () => { await ledger.DeleteAsync(request.Id, ct); return true; }, ct);
}

public record TransferCommand(Guid SourceAccountId, Guid DestinationAccountId, decimal Amount, string? Description = null, DateTimeOffset? Date = null, Guid? Id = null) : IRequest<TransferResult>;
public record TransferResult(decimal SourceBalance, decimal DestinationBalance);

public class TransferCommandHandler(IUnitOfWork unitOfWork, Ledger ledger) : IRequestHandler<TransferCommand, TransferResult>
{
    public Task<TransferResult> Handle(TransferCommand request, CancellationToken ct) =>
        unitOfWork.InTransactionAsync(async () =>
        {
            var (source, destination) = await ledger.TransferAsync(request.SourceAccountId, request.DestinationAccountId, request.Amount, request.Description, request.Date?.UtcDateTime, request.Id, ct);
            return new TransferResult(source, destination);
        }, ct);
}
