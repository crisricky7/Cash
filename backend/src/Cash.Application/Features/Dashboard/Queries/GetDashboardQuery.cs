using Cash.Application.DTOs;
using Cash.Domain.Enums;
using Cash.Domain.Interfaces;
using MediatR;

namespace Cash.Application.Features.Dashboard.Queries;

public record GetDashboardQuery(int? Year, int? Month) : IRequest<DashboardDto>;

public class GetDashboardQueryHandler(IUnitOfWork unitOfWork, HouseholdCalendar calendar) : IRequestHandler<GetDashboardQuery, DashboardDto>
{
    public async Task<DashboardDto> Handle(GetDashboardQuery request, CancellationToken cancellationToken)
    {
        var today = calendar.Today;
        var (fromUtc, toUtc) = calendar.MonthRange(request.Year ?? today.Year, request.Month ?? today.Month);
        var accounts = await unitOfWork.Accounts.GetAllAsync(cancellationToken);
        var categories = await unitOfWork.Categories.GetAllAsync(cancellationToken);
        var totals = await unitOfWork.Transactions.GetTotalsAsync(new(fromUtc, toUtc), cancellationToken);
        var expenses = totals.Where(t => t.Type == TransactionType.Expense).ToList();
        var recentTx = await unitOfWork.Transactions.GetRecentWithDetailsAsync(20, cancellationToken);

        var totalBalance = accounts.Sum(a => a.Balance);
        var monthlyIncome = totals.Where(t => t.Type == TransactionType.Income).Sum(t => t.Total);
        var monthlyExpense = expenses.Sum(t => t.Total);

        var memberExpenses = expenses
            .GroupBy(t => t.MemberName)
            .Select(g => new MemberExpenseSummaryDto(g.Key, g.Sum(x => x.Total)))
            .OrderByDescending(x => x.TotalSpent)
            .ToList();

        var recentDtos = recentTx.Select(TransactionDto.From).ToList();

        var budgetDtos = categories
            .Where(c => c.Type == TransactionType.Expense)
            .Select(c => new CategoryBudgetDto(
                c.Id, c.Name, c.MonthlyBudget,
                expenses.Where(t => t.CategoryId == c.Id).Sum(t => t.Total)
            )).ToList();

        return new DashboardDto(totalBalance, monthlyIncome, monthlyExpense, memberExpenses, recentDtos, budgetDtos);
    }
}
