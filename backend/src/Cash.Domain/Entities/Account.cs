using Cash.Domain.Interfaces;

namespace Cash.Domain.Entities;

public class Account : IHouseholdOwned
{
    public Guid Id { get; set; } = Guid.NewGuid();
    public Guid HouseholdId { get; set; }
    public string Name { get; set; } = string.Empty;
    public string AccountType { get; set; } = "Banco"; // Banco | Billetera Digital | Efectivo | Tarjeta de Crédito | Ahorro | Préstamo (named after the person)
    public decimal Balance { get; set; } // Negative when the household owes it, as in a loan or a card
    public DateOnly? DueDate { get; set; } // When a loan or a card should be paid
    public string Currency { get; set; } = "USD";
    public DateTime CreatedAt { get; set; } = DateTime.UtcNow;
}
