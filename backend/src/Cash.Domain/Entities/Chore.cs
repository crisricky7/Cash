using Cash.Domain.Interfaces;

namespace Cash.Domain.Entities;

public enum ChoreRepeat { Once = 0, Daily = 1, Weekly = 2 }

public class Chore : IHouseholdOwned
{
    public const int EveryDay = 0b1111111;

    public Guid Id { get; set; } = Guid.NewGuid();
    public Guid HouseholdId { get; set; }
    public Guid ChildId { get; set; }
    public string Title { get; set; } = string.Empty;
    public int Minutes { get; set; }
    public ChoreRepeat Repeat { get; set; }
    // For a daily chore, the days of the week when it has to be done: 1 is Monday, 2 is Tuesday, 4 is Wednesday, and so on.
    public int Days { get; set; } = EveryDay;
    public DateTime CreatedAt { get; set; } = DateTime.UtcNow;
}
