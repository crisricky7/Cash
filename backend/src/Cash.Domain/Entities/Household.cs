namespace Cash.Domain.Entities;

public class Household
{
    // Same as the largest plan. Plans do not limit members until payments are real.
    public const int MaxMembers = 7;

    public Guid Id { get; set; } = Guid.NewGuid();
    public string Name { get; set; } = string.Empty;
    public Guid OwnerId { get; set; }
    public DateTime CreatedAt { get; set; } = DateTime.UtcNow;
}
