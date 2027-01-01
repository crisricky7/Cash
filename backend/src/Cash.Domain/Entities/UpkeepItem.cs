using Cash.Domain.Interfaces;

namespace Cash.Domain.Entities;

public enum UpkeepKind
{
    /// <summary>Something to do at home, such as cleaning the water tank.</summary>
    Maintenance = 1,
    /// <summary>Something that stops being valid, such as a passport or a warranty.</summary>
    Expiry = 2
}

/// <summary>A maintenance or an expiry date of the household.</summary>
public class UpkeepItem : IHouseholdOwned
{
    public const int MaxMonths = 240;
    public const int MaxNoticeDays = 365;

    public Guid Id { get; set; } = Guid.NewGuid();
    public Guid HouseholdId { get; set; }
    public string Title { get; set; } = string.Empty;
    public UpkeepKind Kind { get; set; } = UpkeepKind.Maintenance;
    /// <summary>Null once it is done and does not repeat.</summary>
    public DateOnly? DueDate { get; set; }
    /// <summary>Zero when it does not repeat.</summary>
    public int EveryMonths { get; set; }
    /// <summary>How many days before the date the household wants to know.</summary>
    public int NoticeDays { get; set; }
    public string Note { get; set; } = string.Empty;
    public DateOnly? LastDoneOn { get; set; }
    public DateTime CreatedAt { get; set; } = DateTime.UtcNow;
}
