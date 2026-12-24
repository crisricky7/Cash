using Cash.Domain;
using Cash.Domain.Entities;
using Cash.Domain.Interfaces;
using MediatR;

namespace Cash.Application.Features.Planning;

/// <summary>Marks a recurring bill as paid with a movement that is already recorded, such as one from a bank statement.</summary>
public class BillPayments(IUnitOfWork unitOfWork, HouseholdCalendar calendar)
{
    /// <summary>Returns why it is not possible, or null when the bill is now paid. It counts for the month of the movement.</summary>
    public async Task<string?> TryLinkAsync(Guid billId, Transaction transaction, CancellationToken ct)
    {
        var bill = await unitOfWork.Bills.GetByIdAsync(billId, ct);
        if (bill is null) return "El pago fijo no existe.";
        if ((await unitOfWork.Categories.GetByIdAsync(bill.CategoryId, ct))!.Type != transaction.Type)
            return "El movimiento no corresponde a este pago fijo.";
        var day = calendar.ToLocal(transaction.Date);
        if (await unitOfWork.BillPayments.AnyAsync(p => p.TransactionId == transaction.Id, ct)) return "Ese movimiento ya paga un pago fijo.";
        if (await unitOfWork.BillPayments.AnyAsync(p => p.RecurringBillId == billId && p.Year == day.Year && p.Month == day.Month, ct))
            return "Este pago ya está registrado en ese mes.";
        await unitOfWork.BillPayments.AddAsync(new BillPayment { RecurringBillId = billId, Year = day.Year, Month = day.Month, TransactionId = transaction.Id }, ct);
        await unitOfWork.SaveChangesAsync(ct);
        return null;
    }
}

public record LinkBillPaymentCommand(Guid BillId, Guid TransactionId) : IRequest;

public class LinkBillPaymentCommandHandler(IUnitOfWork unitOfWork, BillPayments payments) : IRequestHandler<LinkBillPaymentCommand>
{
    public Task Handle(LinkBillPaymentCommand request, CancellationToken ct) => unitOfWork.InTransactionAsync(async () =>
    {
        // Locked, so its date cannot move to another month meanwhile.
        var transaction = await unitOfWork.Transactions.LockAsync(request.TransactionId, ct) ?? throw new KeyNotFoundException("El movimiento no existe.");
        return await payments.TryLinkAsync(request.BillId, transaction, ct) is { } reason ? throw new ConflictException(reason) : true;
    }, ct);
}
