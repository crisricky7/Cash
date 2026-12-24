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

        var byMonth = (await unitOfWork.Transactions.FindAsync(t => t.Date >= fromUtc && t.Date < toUtc && t.Type != TransactionType.Transfer, ct))
            .ToLookup(t => { var day = calendar.ToLocal(t.Date); return (day.Year, day.Month); });

        return Enumerable.Range(0, request.Count).Select(first.AddMonths).Select(month =>
        {
            var movements = byMonth[(month.Year, month.Month)].ToList();
            var expenses = movements.Where(t => t.Type == TransactionType.Expense).ToList();
            var small = expenses.Where(t => t.Amount <= SmallExpense).ToList();
            return new MonthDto(month.Year, month.Month,
                movements.Where(t => t.Type == TransactionType.Income).Sum(t => t.Amount),
                expenses.Sum(t => t.Amount),
                new SmallExpensesDto(small.Count, small.Sum(t => t.Amount)),
                expenses.Where(t => t.CategoryId is not null).GroupBy(t => t.CategoryId!.Value)
                    .Select(g => new CategoryTotalDto(g.Key, g.Sum(t => t.Amount))).ToList());
        }).ToList();
    }
}
