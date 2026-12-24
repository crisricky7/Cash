using Cash.Domain.Interfaces;

namespace Cash.Domain.Entities;

/// <summary>Something to buy. It stays after it is bought, to suggest it again with its last price.</summary>
public class ShoppingItem : IHouseholdOwned
{
    public Guid Id { get; set; } = Guid.NewGuid();
    public Guid HouseholdId { get; set; }
    public string Name { get; set; } = string.Empty;
    public string Quantity { get; set; } = string.Empty;
    public decimal? Price { get; set; }
    public string AddedBy { get; set; } = string.Empty;
    public DateTime CreatedAt { get; set; } = DateTime.UtcNow;
    /// <summary>Already in the cart, but not paid yet.</summary>
    public bool IsChecked { get; set; }
    public DateTime? BoughtAt { get; set; }
}
