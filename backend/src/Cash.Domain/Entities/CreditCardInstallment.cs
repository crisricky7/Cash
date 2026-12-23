using Cash.Domain.Interfaces;

namespace Cash.Domain.Entities;

public class CreditCardInstallment : IHouseholdOwned
{
    public Guid Id { get; set; } = Guid.NewGuid();
    public Guid HouseholdId { get; set; }
    public string CardName { get; set; } = string.Empty;
    public string Description { get; set; } = string.Empty;
    public decimal TotalAmount { get; set; }
    public int TotalInstallments { get; set; }
    public int PaidInstallments { get; set; }
    public decimal MonthlyQuota => TotalInstallments > 0 ? Math.Round(TotalAmount / TotalInstallments, 2) : 0m;
    // The last installment absorbs the rounding, so the payments add up to the total.
    public decimal NextQuota => PaidInstallments == TotalInstallments - 1
        ? TotalAmount - MonthlyQuota * (TotalInstallments - 1)
        : MonthlyQuota;
    public int CutOffDay { get; set; } = 15;
    public int DueDay { get; set; } = 2;
}
