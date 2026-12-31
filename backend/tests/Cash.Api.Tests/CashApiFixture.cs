using System.Net.Http.Headers;
using System.Net.Http.Json;
using System.Security.Cryptography;
using Cash.Application;
using Microsoft.AspNetCore.Mvc.Testing;
using Microsoft.AspNetCore.TestHost;
using Microsoft.Extensions.DependencyInjection;
using Testcontainers.PostgreSql;

namespace Cash.Api.Tests;

public sealed class CashApiFixture : IAsyncLifetime
{
    private const string ConnectionVariable = "ConnectionStrings__DefaultConnection";
    private const string JwtVariable = "Jwt__Secret";
    private const string RateLimitVariable = "RateLimit__AuthPerMinute";

    private readonly PostgreSqlContainer _postgres = new PostgreSqlBuilder("postgres:17-alpine").Build();
    private WebApplicationFactory<Program>? _factory;

    public HttpClient Anonymous { get; private set; } = null!;
    public HttpClient Authenticated { get; private set; } = null!;

    public async Task InitializeAsync()
    {
        await _postgres.StartAsync();

        // Program reads its settings while it builds the host, so they must exist before the factory starts it.
        Environment.SetEnvironmentVariable(ConnectionVariable, _postgres.GetConnectionString());
        Environment.SetEnvironmentVariable(JwtVariable, Convert.ToHexString(RandomNumberGenerator.GetBytes(32)));

        Environment.SetEnvironmentVariable(RateLimitVariable, "1000");

        _factory = new WebApplicationFactory<Program>();
        Anonymous = _factory.CreateClient();

        Authenticated = await RegisterAsync("Alex Demo", "alex@example.com");
    }

    public async Task<HttpClient> RegisterAsync(string fullName, string? email = null, string? invitationToken = null)
    {
        var response = await Anonymous.PostAsJsonAsync("/api/auth/register", new
        {
            fullName,
            email = email ?? NewEmail(),
            password = Convert.ToHexString(RandomNumberGenerator.GetBytes(16)),
            invitationToken
        });
        response.EnsureSuccessStatusCode();
        return ClientFor((await response.Content.ReadFromJsonAsync<AuthResponse>())!.Token);
    }

    public IServiceProvider Services => _factory!.Services;

    public HttpClient ClientFor(string token)
    {
        var client = _factory!.CreateClient();
        client.DefaultRequestHeaders.Authorization = new AuthenticationHeaderValue("Bearer", token);
        return client;
    }

    public HttpClient CreateClientWithAuthLimit(int perMinute, string? clientIpHeader = null) =>
        _factory!.WithWebHostBuilder(b => b.UseSetting("RateLimit:AuthPerMinute", perMinute.ToString()).UseSetting("RateLimit:ClientIpHeader", clientIpHeader)).CreateClient();

    /// <summary>The same person, on a server where it is always that time.</summary>
    public HttpClient ClientAt(HttpClient person, DateTimeOffset now)
    {
        var clock = new FixedClock(now);
        var client = _factory!.WithWebHostBuilder(b => b.ConfigureTestServices(services => services
            .AddSingleton<TimeProvider>(clock)
            .AddSingleton(new HouseholdCalendar(TimeZoneInfo.FindSystemTimeZoneById("America/Guayaquil"), clock)))).CreateClient();
        client.DefaultRequestHeaders.Authorization = person.DefaultRequestHeaders.Authorization;
        return client;
    }

    private sealed class FixedClock(DateTimeOffset now) : TimeProvider
    {
        public override DateTimeOffset GetUtcNow() => now.ToUniversalTime();
    }

    public static string NewEmail() => $"{Guid.NewGuid():N}@example.com";

    public async Task DisposeAsync()
    {
        Anonymous.Dispose();
        Authenticated.Dispose();
        if (_factory is not null) await _factory.DisposeAsync();
        Environment.SetEnvironmentVariable(ConnectionVariable, null);
        Environment.SetEnvironmentVariable(JwtVariable, null);
        Environment.SetEnvironmentVariable(RateLimitVariable, null);
        await _postgres.DisposeAsync();
    }

    public async Task<Guid> CreateAccountAsync(decimal balance, HttpClient? client = null)
    {
        var response = await (client ?? Authenticated).PostAsJsonAsync("/api/catalogs/accounts", new
        {
            name = $"Test account {Guid.NewGuid():N}",
            accountType = "Banco",
            initialBalance = balance
        });
        response.EnsureSuccessStatusCode();
        var account = await response.Content.ReadFromJsonAsync<CreatedAccount>();
        return account!.Id;
    }

    public async Task<decimal> GetBalanceAsync(Guid accountId, HttpClient? client = null)
    {
        var catalogs = await (client ?? Authenticated).GetFromJsonAsync<CatalogsResponse>("/api/catalogs");
        return catalogs!.Accounts.Single(a => a.Id == accountId).Balance;
    }

    public async Task<Guid> GetCategoryIdAsync(int type, HttpClient? client = null)
    {
        var catalogs = await (client ?? Authenticated).GetFromJsonAsync<CatalogsResponse>("/api/catalogs");
        return catalogs!.Categories.First(c => c.Type == type).Id;
    }

    public Task<HttpResponseMessage> TransferAsync(Guid source, Guid destination, decimal amount, HttpClient? client = null) =>
        (client ?? Authenticated).PostAsJsonAsync("/api/catalogs/accounts/transfer", new
        {
            sourceAccountId = source,
            destinationAccountId = destination,
            amount
        });

    private sealed record AuthResponse(string Token);
    private sealed record CreatedAccount(Guid Id);
    private sealed record CatalogsResponse(List<AccountItem> Accounts, List<CategoryItem> Categories);
    private sealed record CategoryItem(Guid Id, int Type);
    private sealed record AccountItem(Guid Id, decimal Balance);
}

[CollectionDefinition(Name)]
public sealed class CashApiCollection : ICollectionFixture<CashApiFixture>
{
    public const string Name = "Cash API";
}
