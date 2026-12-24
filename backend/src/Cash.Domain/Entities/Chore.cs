using Cash.Domain.Interfaces;

namespace Cash.Domain.Entities;

public enum ChoreRepeat { Once = 0, Daily = 1, Weekly = 2 }

public class Chore : IHouseholdOwned
{
    public Guid Id { get; set; } = Guid.NewGuid();
    public Guid HouseholdId { get; set; }
    public Guid ChildId { get; set; }
    public string Title { get; set; } = string.Empty;
    public int Minutes { get; set; }
    public ChoreRepeat Repeat { get; set; }
    public DateTime CreatedAt { get; set; } = DateTime.UtcNow;
}
