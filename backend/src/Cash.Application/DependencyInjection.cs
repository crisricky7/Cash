using Cash.Application.Features.Transactions;
using Microsoft.Extensions.DependencyInjection;

namespace Cash.Application;

public static class DependencyInjection
{
    public static IServiceCollection AddApplication(this IServiceCollection services, string timeZoneId)
    {
        services.AddMediatR(cfg => cfg.RegisterServicesFromAssembly(typeof(DependencyInjection).Assembly));
        services.AddSingleton(new HouseholdCalendar(TimeZoneInfo.FindSystemTimeZoneById(timeZoneId), TimeProvider.System));
        services.AddScoped<Ledger>();
        services.AddScoped<Features.Planning.BillPayments>();
        services.AddSingleton(TimeProvider.System);
        services.AddScoped<Features.Chores.ScreenTime>();
        return services;
    }
}
