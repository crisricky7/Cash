using Cash.Domain.Interfaces;

namespace Cash.Domain.Entities;

public class RecurringBill : IHouseholdOwned
{
    public Guid Id { get; set; } = Guid.NewGuid();
    public Guid HouseholdId { get; set; }
    public string Name { get; set; } = string.Empty;
    public Guid CategoryId { get; set; }
    public decimal Amount { get; set; }
    public int DueDayOfMonth { get; set; }
}
