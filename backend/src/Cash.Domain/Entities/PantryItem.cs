using Cash.Domain.Interfaces;

namespace Cash.Domain.Entities;

public enum PantryLevel
{
    Enough = 0,
    Low = 1,
    Out = 2
}

/// <summary>Something that the household keeps at home, and how much is left.</summary>
public class PantryItem : IHouseholdOwned
{
    public Guid Id { get; set; } = Guid.NewGuid();
    public Guid HouseholdId { get; set; }
    public string Name { get; set; } = string.Empty;
    public PantryLevel Level { get; set; }
    public DateOnly? ExpiresOn { get; set; }

    /// <summary>What was running out and is enough again is a new one, so the date of the old one goes.</summary>
    public void SetLevel(PantryLevel level)
    {
        if (level == PantryLevel.Enough && Level != PantryLevel.Enough) ExpiresOn = null;
        Level = level;
    }
}
