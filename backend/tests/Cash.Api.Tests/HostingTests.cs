using System.Net;
using System.Net.Http.Headers;
using System.Net.Http.Json;
using System.Text.Json;
using Cash.Infrastructure.Persistence;
using Npgsql;

namespace Cash.Api.Tests;

/// <summary>What the API needs from, and does for, the free plans where it runs.</summary>
[Collection(CashApiCollection.Name)]
public class HostingTests(CashApiFixture api)
{
    private const string Address = "postgresql://owner:p%40ss%2Fword@ep-demo-pooler.us-east-1.aws.neon.tech/neondb?sslmode=require&channel_binding=require";

    [Theory]
    [InlineData(Address)]
    [InlineData($"psql '{Address}'")]
    [InlineData($"DATABASE_URL=\"{Address}\"")]
    public void The_database_address_can_be_pasted_as_the_host_gives_it(string setting)
    {
        var connection = new NpgsqlConnectionStringBuilder(DatabaseConnection.Parse(setting));

        Assert.Equal("ep-demo-pooler.us-east-1.aws.neon.tech", connection.Host);
        Assert.Equal(5432, connection.Port);
        Assert.Equal("neondb", connection.Database);
        Assert.Equal("owner", connection.Username);
        Assert.Equal("p@ss/word", connection.Password);
        Assert.Equal(SslMode.Require, connection.SslMode);
        Assert.Equal(ChannelBinding.Require, connection.ChannelBinding);
    }

    [Fact]
    public void Idle_connections_are_dropped_before_the_database_sleeps_unless_the_setting_says_otherwise()
    {
        const string setting = "Host=localhost;Database=cash_db;Username=postgres;Password=demo";

        Assert.Equal(60, new NpgsqlConnectionStringBuilder(DatabaseConnection.Parse(Address)).ConnectionIdleLifetime);
        Assert.Equal(60, new NpgsqlConnectionStringBuilder(DatabaseConnection.Parse(setting)).ConnectionIdleLifetime);
        Assert.Equal(200, new NpgsqlConnectionStringBuilder(DatabaseConnection.Parse($"{setting};Connection Idle Lifetime=200")).ConnectionIdleLifetime);
    }

    [Theory]
    [InlineData("the-secret-password")]
    [InlineData("postgresql://owner:the-secret-password@host:port/neondb")]
    [InlineData("postgresql://owner:the-secret-password@host/neondb?sslmode=sometimes")]
    public void A_wrong_setting_is_reported_without_its_password(string setting)
    {
        var error = Assert.Throws<InvalidOperationException>(() => DatabaseConnection.Parse(setting));

        Assert.DoesNotContain("the-secret-password", error.ToString());
    }

    [Fact]
    public async Task The_attempts_of_one_address_do_not_block_another_behind_the_same_proxy()
    {
        var client = api.CreateClientWithAuthLimit(perMinute: 1, clientIpHeader: "CF-Connecting-IP");

        Assert.Equal(HttpStatusCode.Unauthorized, await LoginFromAsync("203.0.113.1"));
        Assert.Equal(HttpStatusCode.TooManyRequests, await LoginFromAsync("203.0.113.1"));
        Assert.Equal(HttpStatusCode.Unauthorized, await LoginFromAsync("203.0.113.2"));

        async Task<HttpStatusCode> LoginFromAsync(string address)
        {
            using var request = new HttpRequestMessage(HttpMethod.Post, "/api/auth/login") { Content = JsonContent.Create(new { email = "nobody@example.com", password = "wrong" }) };
            request.Headers.Add("CF-Connecting-IP", address);
            return (await client.SendAsync(request)).StatusCode;
        }
    }

    [Fact]
    public async Task Answers_are_compressed()
    {
        using var request = new HttpRequestMessage(HttpMethod.Get, "/openapi/v1.json");
        request.Headers.AcceptEncoding.Add(new StringWithQualityHeaderValue("gzip"));

        var response = await api.Anonymous.SendAsync(request);

        Assert.Equal(["gzip"], response.Content.Headers.ContentEncoding);
    }

    [Fact]
    public async Task The_version_only_changes_when_someone_changes_something()
    {
        var client = await api.RegisterAsync("Version Demo");
        var before = await VersionAsync(client);
        await client.GetStringAsync("/api/catalogs");
        Assert.Equal(before, await VersionAsync(client));

        await api.CreateAccountAsync(10m, client);
        var after = await VersionAsync(client);

        Assert.NotEqual(before, after);
        // Joining a household is a request without a session, and its members must see it.
        await api.RegisterAsync("Someone Else");
        Assert.NotEqual(after, await VersionAsync(client));
        Assert.Equal(HttpStatusCode.Unauthorized, (await api.Anonymous.GetAsync("/api/version")).StatusCode);
    }

    [Fact]
    public async Task The_light_health_check_says_how_long_the_api_has_been_ready()
    {
        var first = await UptimeAsync();
        await Task.Delay(20);

        Assert.InRange(first, 0, 3_600_000);
        Assert.True(await UptimeAsync() > first);

        async Task<long> UptimeAsync() =>
            (await api.Anonymous.GetFromJsonAsync<JsonElement>("/health/live")).GetProperty("uptimeMs").GetInt64();
    }

    private static async Task<string> VersionAsync(HttpClient client) =>
        (await client.GetFromJsonAsync<JsonElement>("/api/version")).GetProperty("version").GetString()!;
}
