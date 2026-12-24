namespace Cash.Domain.Interfaces;

public interface ICurrentUser
{
    public const string SessionVersionClaim = "sessionVersion";
    /// <summary>Only in the token of a child's device, which has no user.</summary>
    public const string ChildIdClaim = "childId";

    Guid? UserId { get; }
    Guid? ChildId { get; }
    Guid? HouseholdId { get; }
    string FullName { get; }
}
