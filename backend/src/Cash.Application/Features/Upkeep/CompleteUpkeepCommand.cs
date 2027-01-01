using Cash.Application.Features.Transactions;
using Cash.Domain;
using Cash.Domain.Enums;
using Cash.Domain.Interfaces;
using MediatR;

namespace Cash.Application.Features.Upkeep;

/// <summary>
/// Marks a maintenance as done, or something that expired as renewed, and records what it cost, if anything.
/// Sending it again with the same <paramref name="MovementId"/> changes nothing.
/// </summary>
/// <param name="DueDate">The date that the person saw, with <paramref name="LastDoneOn"/>. If someone else changed them first, nothing is done.</param>
/// <param name="NextDueDate">Null when it does not repeat.</param>
public record CompleteUpkeepCommand(Guid Id, Guid MovementId, DateOnly? DueDate, DateOnly? LastDoneOn, DateOnly DoneOn, DateOnly? NextDueDate,
    decimal? Amount = null, Guid? AccountId = null, Guid? CategoryId = null) : IRequest;

public class CompleteUpkeepCommandHandler(IUnitOfWork unitOfWork, Ledger ledger, HouseholdCalendar calendar) : IRequestHandler<CompleteUpkeepCommand>
{
    public Task Handle(CompleteUpkeepCommand request, CancellationToken ct) => unitOfWork.InTransactionAsync(async () =>
    {
        var today = DateOnly.FromDateTime(calendar.Today);
        // A phone in another time zone can be a day ahead.
        if (request.DoneOn > today.AddDays(1)) throw new InvalidRequestException("La fecha en que se hizo no puede ser futura.");
        if (request.NextDueDate <= request.DoneOn) throw new InvalidRequestException("La próxima fecha debe ser posterior a la fecha en que se hizo.");
        if (request.Amount is not null && (request.MovementId == Guid.Empty || request.AccountId is null || request.CategoryId is null))
            throw new InvalidRequestException("Para anotar el costo hacen falta una cuenta y una categoría.");

        var item = await unitOfWork.Upkeep.LockAsync(request.Id, ct) ?? throw new KeyNotFoundException("Ese mantenimiento o vencimiento ya no existe.");
        var isRepeated = request.Amount is null
            ? item.LastDoneOn == request.DoneOn && item.DueDate == request.NextDueDate
            : await unitOfWork.Transactions.AnyAsync(t => t.Id == request.MovementId, ct);
        if (isRepeated) return true;
        if (item.DueDate != request.DueDate || item.LastDoneOn != request.LastDoneOn)
            throw new ConflictException("Otra persona ya lo cambió. Revísalo y vuelve a intentarlo.");

        item.LastDoneOn = request.DoneOn;
        item.DueDate = request.NextDueDate;
        await unitOfWork.SaveChangesAsync(ct);
        if (request.Amount is { } amount)
        {
            // Today's keeps its hour, so it goes before the older movements of the day.
            DateTime? date = request.DoneOn >= today ? null : calendar.StartOfDay(request.DoneOn).AddHours(12);
            await ledger.RecordAsync(request.AccountId!.Value, request.CategoryId!.Value, amount, TransactionType.Expense, item.Title, date, id: request.MovementId, ct: ct);
        }
        return true;
    }, ct);
}
