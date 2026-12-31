using System.Globalization;
using Cash.Application;
using Cash.Application.DTOs;
using Cash.Domain;
using Cash.Domain.Enums;
using Cash.Domain.Interfaces;

namespace Cash.Api;

public static class TransactionSearchEndpoint
{
    private const int MaxPage = 200;

    public static void MapTransactionSearch(this IEndpointRouteBuilder app) =>
        app.MapGet("/api/transactions/search", async ([AsParameters] TransactionQuery query, string? after, int? count, IUnitOfWork uow, HouseholdCalendar calendar, CancellationToken ct) =>
        {
            var size = count ?? 50;
            if (size is < 1 or > MaxPage) throw new InvalidRequestException($"Pide entre 1 y {MaxPage} movimientos.");
            var filter = query.ToFilter(calendar);
            // One more than the page tells whether there is another one.
            var found = await uow.Transactions.SearchAsync(filter, after is null ? null : ReadCursor(after), size + 1, ct);
            var items = found.Take(size).ToList();
            var next = found.Count > size ? $"{items[^1].Date.Ticks}_{items[^1].Id:N}" : null;
            // The totals are the same for every page.
            var totals = after is null ? await uow.Transactions.GetTotalsAsync(filter, ct) : null;
            return TypedResults.Ok(new TransactionPage([.. items.Select(TransactionDto.From)], next, totals is null ? null : new(
                totals.Sum(t => t.Count),
                totals.Where(t => t.Type == TransactionType.Income).Sum(t => t.Total),
                totals.Where(t => t.Type == TransactionType.Expense).Sum(t => t.Total))));
        }).RequireAuthorization();

    private static TransactionCursor ReadCursor(string text) =>
        text.Split('_') is [var ticks, var id] && long.TryParse(ticks, CultureInfo.InvariantCulture, out var value)
            && value >= 0 && value <= DateTime.MaxValue.Ticks && Guid.TryParse(id, out var guid)
            ? new(new DateTime(value, DateTimeKind.Utc), guid)
            : throw new InvalidRequestException("La página no es válida.");
}

/// <summary>The same filters for the search and for the export.</summary>
/// <param name="Text">A movement matches with any of them. The app shows some stored names in other languages, and sends both.</param>
/// <param name="From">First day.</param>
/// <param name="To">Last day, included.</param>
public record TransactionQuery(string[]? Text, decimal? Amount, TransactionType? Type, Guid? AccountId, Guid? CategoryId, string? Member, DateOnly? From, DateOnly? To)
{
    public TransactionFilter ToFilter(HouseholdCalendar calendar) => new(
        From is { } from ? calendar.StartOfDay(from) : null,
        To is { } to && to < DateOnly.MaxValue ? calendar.StartOfDay(to.AddDays(1)) : null,
        Text?.Where(t => !string.IsNullOrWhiteSpace(t)).ToArray(), Amount, Type, AccountId, CategoryId, Member);
}

/// <param name="Next">What to send as "after" to get the next page. Null on the last one.</param>
/// <param name="Totals">Of every page. Only the first page brings them.</param>
public record TransactionPage(IReadOnlyList<TransactionDto> Items, string? Next, TransactionPageTotals? Totals);
public record TransactionPageTotals(int Count, decimal Income, decimal Expense);
