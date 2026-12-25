using Cash.Domain.Entities;
using Cash.Domain.Enums;
using Cash.Domain.Interfaces;

namespace Cash.Application.DTOs;

public record AuthResponseDto(Guid UserId, Guid HouseholdId, string FullName, string Email, string Role, string Token, string? RecoveryCode = null)
{
    public static AuthResponseDto For(User user, IJwtProvider jwt, string? recoveryCode = null) =>
        new(user.Id, user.HouseholdId, user.FullName, user.Email, user.Role, jwt.GenerateToken(user), recoveryCode);
}
public record MemberExpenseSummaryDto(string MemberName, decimal TotalSpent);
public record TransactionDto(Guid Id, string Description, decimal Amount, TransactionType Type, string CategoryName, string AccountName, string? DestinationAccountName, string MemberName, DateTime Date, Guid? InstallmentId, Guid? UserId)
{
    public static TransactionDto From(Transaction t) => new(
        t.Id, t.Description, t.Amount, t.Type,
        t.Category?.Name ?? (t.Type == TransactionType.Transfer ? "Transferencia" : "General"),
        t.Account?.Name ?? "Cuenta", t.DestinationAccount?.Name, t.MemberName, t.Date, t.InstallmentId, t.UserId);
}
public record CategoryBudgetDto(Guid CategoryId, string CategoryName, decimal MonthlyBudget, decimal SpentAmount);
public record DashboardDto(decimal TotalBalance, decimal MonthlyIncome, decimal MonthlyExpense, IReadOnlyList<MemberExpenseSummaryDto> MemberExpenses, IReadOnlyList<TransactionDto> RecentTransactions, IReadOnlyList<CategoryBudgetDto> Budgets);
public record CatalogsDto(IReadOnlyList<AccountItemDto> Accounts, IReadOnlyList<CategoryItemDto> Categories);
public record AccountItemDto(Guid Id, string Name, string AccountType, decimal Balance, DateOnly? DueDate);
public record CategoryItemDto(Guid Id, string Name, TransactionType Type, decimal MonthlyBudget, string Bucket503020);
