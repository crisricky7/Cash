using Cash.Application.Features.Transactions;
using Cash.Domain;
using Cash.Domain.Entities;
using Cash.Domain.Interfaces;
using MediatR;

namespace Cash.Application.Features.Planning;

/// <summary>Records this month's payment as an expense, or as an income when the bill has an income category. <paramref name="Amount"/> and <paramref name="CategoryId"/> replace the bill's own for this payment.</summary>
public record PayBillCommand(Guid BillId, Guid AccountId, decimal? Amount, Guid? CategoryId = null) : IRequest<Guid>;

public class PayBillCommandHandler(IUnitOfWork unitOfWork, Ledger ledger, HouseholdCalendar calendar) : IRequestHandler<PayBillCommand, Guid>
{
    public Task<Guid> Handle(PayBillCommand request, CancellationToken ct) => unitOfWork.InTransactionAsync(async () =>
    {
        var bill = await unitOfWork.Bills.GetByIdAsync(request.BillId, ct) ?? throw new KeyNotFoundException("El pago fijo no existe.");
        var today = calendar.Today;
        if (await unitOfWork.BillPayments.AnyAsync(p => p.RecurringBillId == bill.Id && p.Year == today.Year && p.Month == today.Month, ct))
            throw new ConflictException("Este pago ya está registrado este mes.");

        var type = (await unitOfWork.Categories.GetByIdAsync(bill.CategoryId, ct))!.Type;
        var transaction = await ledger.RecordAsync(request.AccountId, request.CategoryId ?? bill.CategoryId, request.Amount ?? bill.Amount, type, bill.Name, ct: ct);
        await unitOfWork.BillPayments.AddAsync(new BillPayment
        {
            RecurringBillId = bill.Id,
            Year = today.Year,
            Month = today.Month,
            TransactionId = transaction.Id
        }, ct);
        await unitOfWork.SaveChangesAsync(ct);
        return transaction.Id;
    }, ct);
}
