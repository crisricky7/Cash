using Cash.Domain.Interfaces;

namespace Cash.Domain.Entities;

public class Account : IHouseholdOwned
{
    public Guid Id { get; set; } = Guid.NewGuid();
    public Guid HouseholdId { get; set; }
    public string Name { get; set; } = string.Empty;
    public string AccountType { get; set; } = "Banco"; // Banco | Billetera Digital | Efectivo | Tarjeta de Crédito | Ahorro | Préstamo (named after the person; negative when the household owes)
    public decimal Balance { get; set; }
    public DateOnly? DueDate { get; set; } // When a loan should be paid
    public string Currency { get; set; } = "USD";
    public DateTime CreatedAt { get; set; } = DateTime.UtcNow;
}
