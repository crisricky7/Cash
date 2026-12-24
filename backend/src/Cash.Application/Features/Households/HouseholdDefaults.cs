using Cash.Domain.Entities;
using Cash.Domain.Enums;
using Cash.Domain.Interfaces;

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

    /// <summary>Creates a household for its owner, who may be new or may come from another household.</summary>
    public static async Task CreateForAsync(User owner, IUnitOfWork uow, CancellationToken ct)
    {
        var household = new Household { Name = $"Hogar de {owner.FullName}", OwnerId = owner.Id };
        owner.HouseholdId = household.Id;
        await uow.Households.AddAsync(household, ct);
        foreach (var account in Accounts(household.Id)) await uow.Accounts.AddAsync(account, ct);
        foreach (var category in Categories(household.Id)) await uow.Categories.AddAsync(category, ct);
    }

    private static Category Expense(Guid householdId, string name, string icon, decimal budget, string bucket) =>
        new() { HouseholdId = householdId, Name = name, Icon = icon, Type = TransactionType.Expense, MonthlyBudget = budget, Bucket503020 = bucket };

    private static Category Income(Guid householdId, string name) =>
        new() { HouseholdId = householdId, Name = name, Icon = "payments", Type = TransactionType.Income };
}
