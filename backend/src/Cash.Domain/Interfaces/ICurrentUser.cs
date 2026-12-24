namespace Cash.Domain.Interfaces;

public interface ICurrentUser
{
    public const string SessionVersionClaim = "sessionVersion";

    Guid? UserId { get; }
    Guid? HouseholdId { get; }
    string FullName { get; }
}
