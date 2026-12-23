using Cash.Domain.Interfaces;

namespace Cash.Domain.Entities;

public class HouseholdInvitation : IHouseholdOwned
{
    public Guid Id { get; set; } = Guid.NewGuid();
    public Guid HouseholdId { get; set; }
    public string InvitedName { get; set; } = string.Empty;
    public string InvitedEmail { get; set; } = string.Empty;
    public string InvitationToken { get; set; } = string.Empty;
    public string Status { get; set; } = "Pending";
    public DateTime SentAt { get; set; } = DateTime.UtcNow;
    public DateTime ExpiresAt { get; set; } = DateTime.UtcNow.AddDays(7);
    public DateTime? AcceptedAt { get; set; }
}
