using Cash.Domain.Interfaces;

namespace Cash.Domain.Entities;

public enum ChoreStatus { Pending = 0, Approved = 1, Rejected = 2 }

/// <summary>A chore that a child says is done. The minutes count once an adult approves it.</summary>
public class ChoreCompletion : IHouseholdOwned
{
    public Guid Id { get; set; } = Guid.NewGuid();
    public Guid HouseholdId { get; set; }
    public Guid ChildId { get; set; }
    public Guid ChoreId { get; set; }
    // Copied from the chore, so editing it later does not change what was agreed.
    public string Title { get; set; } = string.Empty;
    public int Minutes { get; set; }
    // The day, or the Monday of the week, that it counts for. A chore counts once per period.
    public DateOnly Period { get; set; }
    public ChoreStatus Status { get; set; }
    public DateTime CreatedAt { get; set; } = DateTime.UtcNow;
}
