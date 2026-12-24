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
    // Sum of the payments made. Undoing one leaves the right amount pending, whichever payment it was.
    public decimal PaidAmount { get; set; }
    // Rounds down to the cent. What is left spreads over the later payments, and the last one settles the total.
    public decimal NextQuota
    {
        get
        {
            var remaining = TotalInstallments - PaidInstallments;
            return remaining <= 0 ? 0m : Math.Round((TotalAmount - PaidAmount) / remaining, 2, MidpointRounding.ToZero);
        }
    }
    public int CutOffDay { get; set; } = 15;
    public int DueDay { get; set; } = 2;
}
