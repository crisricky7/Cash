using Cash.Domain;
using Cash.Domain.Enums;
using Cash.Domain.Interfaces;
using MediatR;

namespace Cash.Application.Features.Dashboard.Queries;

/// <summary>Totals of the last <paramref name="Count"/> months, oldest first, ending in the current one.</summary>
public record GetMonthsQuery(int Count) : IRequest<IReadOnlyList<MonthDto>>;

/// <param name="Small">Expenses of up to <see cref="GetMonthsQueryHandler.SmallExpense"/>.</param>
public record MonthDto(int Year, int Month, decimal Income, decimal Expense, SmallExpensesDto Small, IReadOnlyList<CategoryTotalDto> Categories);
public record SmallExpensesDto(int Count, decimal Total);
public record CategoryTotalDto(Guid CategoryId, decimal Total);

public class GetMonthsQueryHandler(IUnitOfWork unitOfWork, HouseholdCalendar calendar) : IRequestHandler<GetMonthsQuery, IReadOnlyList<MonthDto>>
{
    public const decimal SmallExpense = 15m;

    public async Task<IReadOnlyList<MonthDto>> Handle(GetMonthsQuery request, CancellationToken ct)
    {
        if (request.Count is < 1 or > 24) throw new InvalidRequestException("El número de meses debe estar entre 1 y 24.");
        var today = calendar.Today;
        var last = new DateTime(today.Year, today.Month, 1);
        var first = last.AddMonths(1 - request.Count);
        var fromUtc = calendar.MonthRange(first.Year, first.Month).FromUtc;
        var toUtc = calendar.MonthRange(last.Year, last.Month).ToUtc;

        var byMonth = (await unitOfWork.Transactions.GetMonthTotalsAsync(fromUtc, toUtc, calendar.TimeZoneId, SmallExpense, ct)).ToLookup(t => (t.Year, t.Month));

        return Enumerable.Range(0, request.Count).Select(first.AddMonths).Select(month =>
        {
            var totals = byMonth[(month.Year, month.Month)].ToList();
            var expenses = totals.Where(t => t.Type == TransactionType.Expense).ToList();
            return new MonthDto(month.Year, month.Month,
                totals.Where(t => t.Type == TransactionType.Income).Sum(t => t.Total),
                expenses.Sum(t => t.Total),
                new SmallExpensesDto(expenses.Sum(t => t.SmallCount), expenses.Sum(t => t.SmallTotal)),
                [.. expenses.Where(t => t.CategoryId is not null).Select(t => new CategoryTotalDto(t.CategoryId!.Value, t.Total))]);
        }).ToList();
    }
}
