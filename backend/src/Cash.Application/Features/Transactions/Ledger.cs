using Cash.Domain;
using Cash.Domain.Entities;
using Cash.Domain.Enums;
using Cash.Domain.Interfaces;

namespace Cash.Application.Features.Transactions;

/// <summary>Records movements together with their effect on account balances. Call it inside a database transaction.</summary>
public class Ledger(IUnitOfWork unitOfWork, ICurrentUser currentUser, HouseholdCalendar calendar)
{
    public const decimal MaxAmount = 1_000_000_000m;

    public static void RequireValidAmount(decimal amount)
    {
        if (amount <= 0 || amount > MaxAmount) throw new InvalidRequestException("El monto debe ser mayor a 0.");
        if (decimal.Round(amount, 2) != amount) throw new InvalidRequestException("El monto admite máximo dos decimales.");
    }

    /// <param name="id">Set by an app that may send the same movement twice, after losing the connection. It is recorded once.</param>
    public async Task<Transaction> RecordAsync(
        Guid accountId, Guid categoryId, decimal amount, TransactionType type, string? description,
        DateTime? dateUtc = null, Guid? installmentId = null, Guid? id = null, CancellationToken ct = default)
    {
        if (id is { } sent && await unitOfWork.Transactions.GetByIdAsync(sent, ct) is { } recorded) return recorded;
        RequireValidAmount(amount);
        if (type is not (TransactionType.Income or TransactionType.Expense))
            throw new InvalidRequestException("El tipo debe ser ingreso o gasto. Usa la transferencia entre cuentas para mover dinero.");

        var account = await unitOfWork.Accounts.GetByIdAsync(accountId, ct) ?? throw new KeyNotFoundException("La cuenta no existe.");
        var category = await unitOfWork.Categories.GetByIdAsync(categoryId, ct) ?? throw new KeyNotFoundException("La categoría no existe.");
        if (category.Type != type) throw new InvalidRequestException("La categoría no corresponde al tipo de movimiento.");

        var transaction = new Transaction
        {
            Id = id ?? Guid.NewGuid(),
            AccountId = account.Id,
            CategoryId = category.Id,
            InstallmentId = installmentId,
            UserId = currentUser.UserId,
            MemberName = currentUser.FullName,
            Amount = amount,
            Type = type,
            Description = string.IsNullOrWhiteSpace(description) ? category.Name : description.Trim(),
            Date = dateUtc ?? DateTime.UtcNow
        };
        await unitOfWork.Transactions.AddAsync(transaction, ct);
        await unitOfWork.SaveChangesAsync(ct);
        await unitOfWork.Accounts.AdjustBalanceAsync(account.Id, type == TransactionType.Income ? amount : -amount, ct);
        return transaction;
    }

    public async Task<(decimal SourceBalance, decimal DestinationBalance)> TransferAsync(Guid sourceId, Guid destinationId, decimal amount, string? description, DateTime? dateUtc = null, Guid? id = null, CancellationToken ct = default)
    {
        RequireValidAmount(amount);
        if (sourceId == destinationId) throw new InvalidRequestException("La cuenta de origen y la de destino deben ser distintas.");

        var source = await unitOfWork.Accounts.GetByIdAsync(sourceId, ct) ?? throw new KeyNotFoundException("La cuenta de origen no existe.");
        var destination = await unitOfWork.Accounts.GetByIdAsync(destinationId, ct) ?? throw new KeyNotFoundException("La cuenta de destino no existe.");

        if (id is { } sent && await unitOfWork.Transactions.AnyAsync(t => t.Id == sent, ct)) return (source.Balance, destination.Balance);

        await unitOfWork.Transactions.AddAsync(new Transaction
        {
            Id = id ?? Guid.NewGuid(),
            Date = dateUtc ?? DateTime.UtcNow,
            AccountId = source.Id,
            DestinationAccountId = destination.Id,
            UserId = currentUser.UserId,
            MemberName = currentUser.FullName,
            Amount = amount,
            Type = TransactionType.Transfer,
            Description = string.IsNullOrWhiteSpace(description) ? $"Transferencia: {source.Name} → {destination.Name}" : description.Trim()
        }, ct);
        await unitOfWork.SaveChangesAsync(ct);
        var balances = await AdjustBalancesAsync([(sourceId, -amount), (destinationId, amount)], ct);
        return (balances[sourceId], balances[destinationId]);
    }

    /// <summary>Corrects a movement and moves the balances from what it was to what it is now. The type stays the same.</summary>
    /// <param name="categoryId">Ignored in a transfer.</param>
    /// <param name="destinationId">Only for a transfer.</param>
    public async Task UpdateAsync(Guid transactionId, Guid accountId, Guid? categoryId, Guid? destinationId, decimal amount, string? description, DateTime dateUtc, CancellationToken ct = default)
    {
        RequireValidAmount(amount);
        var transaction = await unitOfWork.Transactions.LockAsync(transactionId, ct) ?? throw new KeyNotFoundException("El movimiento no existe.");
        var before = Effects(transaction);

        if (transaction.InstallmentId is not null && amount != transaction.Amount)
            throw new ConflictException("Este movimiento paga una cuota, así que su monto no se puede cambiar.");
        var (oldDay, newDay) = (calendar.ToLocal(transaction.Date), calendar.ToLocal(dateUtc));
        if ((oldDay.Year, oldDay.Month) != (newDay.Year, newDay.Month) && await unitOfWork.BillPayments.AnyAsync(p => p.TransactionId == transactionId, ct))
            throw new ConflictException("Este movimiento paga un pago fijo, así que su fecha debe quedar en el mismo mes.");

        // An account or category that did not change is not checked again.
        if (accountId != transaction.AccountId && !await unitOfWork.Accounts.AnyAsync(a => a.Id == accountId, ct))
            throw new KeyNotFoundException("La cuenta no existe.");
        if (transaction.Type == TransactionType.Transfer)
        {
            if (destinationId is not { } destination) throw new InvalidRequestException("Falta la cuenta de destino.");
            if (destination == accountId) throw new InvalidRequestException("La cuenta de origen y la de destino deben ser distintas.");
            if (destination != transaction.DestinationAccountId && !await unitOfWork.Accounts.AnyAsync(a => a.Id == destination, ct))
                throw new KeyNotFoundException("La cuenta de destino no existe.");
            transaction.DestinationAccountId = destination;
        }
        else
        {
            if (categoryId is not { } id) throw new InvalidRequestException("Falta la categoría.");
            var category = await unitOfWork.Categories.GetByIdAsync(id, ct) ?? throw new KeyNotFoundException("La categoría no existe.");
            if (category.Type != transaction.Type) throw new InvalidRequestException("La categoría no corresponde al tipo de movimiento.");
            transaction.CategoryId = category.Id;
        }

        transaction.AccountId = accountId;
        transaction.Amount = amount;
        if (!string.IsNullOrWhiteSpace(description)) transaction.Description = description.Trim();
        transaction.Date = dateUtc;
        await unitOfWork.SaveChangesAsync(ct);
        await AdjustBalancesAsync([.. before.Select(e => (e.AccountId, -e.Delta)), .. Effects(transaction)], ct);
    }

    public async Task DeleteAsync(Guid transactionId, CancellationToken ct = default)
    {
        var transaction = await unitOfWork.Transactions.LockAsync(transactionId, ct) ?? throw new KeyNotFoundException("El movimiento no existe.");
        var effects = Effects(transaction);
        unitOfWork.Transactions.Delete(transaction);
        await unitOfWork.SaveChangesAsync(ct);
        await AdjustBalancesAsync(effects.Select(e => (e.AccountId, -e.Delta)), ct);

        if (transaction.InstallmentId is { } installmentId)
        {
            var installment = await unitOfWork.Installments.GetByIdAsync(installmentId, ct);
            if (installment is not null && !await unitOfWork.Installments.TryChangePaidAsync(installmentId, installment.PaidInstallments, -1, -transaction.Amount, ct))
                throw new ConflictException("Otra persona cambió este diferido. Vuelve a intentarlo.");
        }
    }

    private static List<(Guid AccountId, decimal Delta)> Effects(Transaction t) => t switch
    {
        { Type: TransactionType.Transfer, DestinationAccountId: { } destinationId } => [(t.AccountId, -t.Amount), (destinationId, t.Amount)],
        { Type: TransactionType.Income } => [(t.AccountId, t.Amount)],
        _ => [(t.AccountId, -t.Amount)]
    };

    // Always locks accounts in the same order, so two opposite transfers cannot deadlock.
    private async Task<Dictionary<Guid, decimal>> AdjustBalancesAsync(IEnumerable<(Guid Id, decimal Delta)> changes, CancellationToken ct)
    {
        var balances = new Dictionary<Guid, decimal>();
        foreach (var account in changes.GroupBy(c => c.Id).OrderBy(g => g.Key))
            balances[account.Key] = await unitOfWork.Accounts.AdjustBalanceAsync(account.Key, account.Sum(c => c.Delta), ct);
        return balances;
    }
}
