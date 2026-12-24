using Cash.Domain.Interfaces;

namespace Cash.Domain.Entities;

public class RecurringBill : IHouseholdOwned
{
    public static readonly int[] Frequencies = [1, 2, 3, 6, 12];

    public Guid Id { get; set; } = Guid.NewGuid();
    public Guid HouseholdId { get; set; }
    public string Name { get; set; } = string.Empty;
    public Guid CategoryId { get; set; }
    public decimal Amount { get; set; }
    public int DueDayOfMonth { get; set; }
    /// <summary>1, 2, 3, 6 or 12. All divide a year, so a bill is due in the same months every year.</summary>
    public int EveryMonths { get; set; } = 1;
    /// <summary>A month in which it is due, from 1 to 12. It does not matter for a monthly bill.</summary>
    public int DueMonth { get; set; } = 1;
}
