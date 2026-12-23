using Cash.Domain.Interfaces;

namespace Cash.Domain.Entities;

public class BillPayment : IHouseholdOwned
{
    public Guid Id { get; set; } = Guid.NewGuid();
    public Guid HouseholdId { get; set; }
    public Guid RecurringBillId { get; set; }
    public int Year { get; set; }
    public int Month { get; set; }
    public Guid TransactionId { get; set; }
}
