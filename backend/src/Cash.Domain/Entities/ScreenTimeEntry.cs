using Cash.Domain.Interfaces;

namespace Cash.Domain.Entities;

/// <summary>Minutes that a child earned (positive) or used (negative).</summary>
public class ScreenTimeEntry : IHouseholdOwned
{
    public Guid Id { get; set; } = Guid.NewGuid();
    public Guid HouseholdId { get; set; }
    public Guid ChildId { get; set; }
    public int Minutes { get; set; }
    public string Description { get; set; } = string.Empty;
    public DateTime Date { get; set; } = DateTime.UtcNow;
}
