namespace Cash.Domain.Interfaces;

/// <summary>Data that only the members of one household can read or change.</summary>
public interface IHouseholdOwned
{
    Guid HouseholdId { get; set; }
}
