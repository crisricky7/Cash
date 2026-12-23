namespace Cash.Domain.Interfaces;

public interface ICurrentUser
{
    Guid? UserId { get; }
    Guid? HouseholdId { get; }
    string FullName { get; }
}
