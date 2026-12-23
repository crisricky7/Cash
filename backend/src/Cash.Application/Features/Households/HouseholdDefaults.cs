using Cash.Domain.Entities;
using Cash.Domain.Enums;

namespace Cash.Application.Features.Households;

/// <summary>What a new household starts with. The Flutter app starts with the same data.</summary>
public static class HouseholdDefaults
{
    private const string Needs = "Necesidades (50%)";
    private const string Wants = "Deseos / Estilo de Vida (30%)";

    public static IEnumerable<Account> Accounts(Guid householdId) =>
    [
        new() { HouseholdId = householdId, Name = "Cuenta Bancaria Principal", AccountType = "Banco" },
        new() { HouseholdId = householdId, Name = "Billetera Digital (Payphone / Deuna)", AccountType = "Billetera Digital" },
        new() { HouseholdId = householdId, Name = "Efectivo Disponible", AccountType = "Efectivo" }
    ];

    public static IEnumerable<Category> Categories(Guid householdId) =>
    [
        Expense(householdId, "Supermercado y Alimentación", "shopping_cart", 400m, Needs),
        Expense(householdId, "Servicios Básicos (Luz/Agua/Internet)", "bolt", 150m, Needs),
        Expense(householdId, "Educación y Salud", "school", 200m, Needs),
        Expense(householdId, "Transporte y Combustible", "directions_car", 120m, Needs),
        Expense(householdId, "Restaurantes, Salidas y Ocio", "restaurant", 100m, Wants),
        Income(householdId, "Sueldo / Ingreso Principal"),
        Income(householdId, "Honorarios / Otros Ingresos")
    ];

    private static Category Expense(Guid householdId, string name, string icon, decimal budget, string bucket) =>
        new() { HouseholdId = householdId, Name = name, Icon = icon, Type = TransactionType.Expense, MonthlyBudget = budget, Bucket503020 = bucket };

    private static Category Income(Guid householdId, string name) =>
        new() { HouseholdId = householdId, Name = name, Icon = "payments", Type = TransactionType.Income };
}
