using System.Net;
using System.Net.Http.Json;
using System.Text.Json;

namespace Cash.Api.Tests;

[Collection(CashApiCollection.Name)]
public class SearchTests(CashApiFixture api)
{
    [Fact]
    public async Task Pages_bring_every_movement_once_and_newest_first()
    {
        var home = await api.RegisterAsync("Searcher");
        var accountId = await api.CreateAccountAsync(1000m, home);
        var categoryId = await api.GetCategoryIdAsync(2, home);
        // Several of the same moment, so that a page ends in the middle of them.
        var moment = DateTime.UtcNow.Date.AddDays(-3);
        for (var i = 1; i <= 7; i++) await RecordAsync(home, accountId, categoryId, i, "Bread", i <= 5 ? moment : moment.AddHours(i));

        var pages = new List<JsonElement>();
        var next = "";
        while (next is not null)
        {
            pages.Add(await SearchAsync(home, $"count=3{(next == "" ? "" : $"&after={next}")}"));
            next = pages[^1].GetProperty("next").GetString();
        }

        Assert.Equal([3, 3, 1], pages.Select(p => Items(p).Count));
        var all = pages.SelectMany(Items).ToList();
        Assert.Equal(7, all.Select(t => t.GetProperty("id").GetGuid()).Distinct().Count());
        Assert.Equal([7m, 6m], all.Take(2).Select(Amount));
        Assert.Equal((7, 0m, 28m), Totals(pages[0]));
        Assert.Equal(JsonValueKind.Null, pages[1].GetProperty("totals").ValueKind);
    }

    [Fact]
    public async Task Filters_can_be_combined()
    {
        var home = await api.RegisterAsync("Searcher");
        var (bank, cash) = (await api.CreateAccountAsync(1000m, home), await api.CreateAccountAsync(0m, home));
        var (expense, income) = (await api.GetCategoryIdAsync(2, home), await api.GetCategoryIdAsync(1, home));
        // 02:00 UTC is still the day before in Ecuador.
        await RecordAsync(home, bank, expense, 10m, "CAFÉ de la Mañana", new DateTime(2026, 3, 2, 2, 0, 0, DateTimeKind.Utc));
        await RecordAsync(home, bank, expense, 25.5m, "100% algodón", new DateTime(2026, 3, 2, 12, 0, 0, DateTimeKind.Utc));
        await RecordAsync(home, cash, income, 25.5m, "Venta", new DateTime(2026, 3, 5, 12, 0, 0, DateTimeKind.Utc), type: 1);
        (await api.TransferAsync(bank, cash, 40m, home)).EnsureSuccessStatusCode();

        Assert.Equal([10m], await AmountsAsync("text=cafe"));
        Assert.Equal([10m], await AmountsAsync("text=MAÑANA"));
        Assert.Empty(await AmountsAsync("text=manana"));
        Assert.Equal([25.5m, 10m], await AmountsAsync("text=venta&text=cafe&text=nothing"));
        Assert.Equal(4, (await AmountsAsync("text=%20")).Count);
        // A percent sign is only a character of the text.
        Assert.Equal([25.5m], await AmountsAsync("text=0%25%20a"));
        Assert.Empty(await AmountsAsync("text=%25venta"));
        Assert.Equal([25.5m, 25.5m], await AmountsAsync("text=25.50&amount=25.5"));
        Assert.Equal([25.5m], await AmountsAsync("text=25.50&amount=25.5&type=1"));
        Assert.Equal([40m, 25.5m], await AmountsAsync($"accountId={cash}"));
        Assert.Equal([25.5m, 10m], await AmountsAsync($"categoryId={expense}"));
        Assert.Equal([10m], await AmountsAsync("from=2026-03-01&to=2026-03-01"));
        Assert.Equal([25.5m, 25.5m], await AmountsAsync("from=2026-03-02&to=2026-03-05"));
        Assert.Equal(4, (await AmountsAsync("member=Searcher")).Count);
        Assert.Empty(await AmountsAsync("member=Someone"));
        Assert.Equal((2, 25.5m, 25.5m), Totals(await SearchAsync(home, "from=2026-03-02&to=2026-03-05")));

        var csv = (await home.GetStringAsync("/api/reports/export-csv?from=2026-03-02&to=2026-03-05&type=2")).TrimEnd().Split('\n');
        Assert.Equal(2, csv.Length);
        Assert.Contains("100% algodón", csv[1]);

        async Task<List<decimal>> AmountsAsync(string query) => [.. Items(await SearchAsync(home, query)).Select(Amount)];
    }

    [Fact]
    public async Task It_only_finds_movements_of_the_own_household()
    {
        var home = await api.RegisterAsync("Searcher");
        await RecordAsync(home, await api.CreateAccountAsync(10m, home), await api.GetCategoryIdAsync(2, home), 1m, "Secret", DateTime.UtcNow);

        var stranger = await SearchAsync(await api.RegisterAsync("Stranger"), "text=secret");

        Assert.Empty(Items(stranger));
        Assert.Equal((0, 0m, 0m), Totals(stranger));
        Assert.Equal(HttpStatusCode.Unauthorized, (await api.Anonymous.GetAsync("/api/transactions/search")).StatusCode);
    }

    [Theory]
    [InlineData("count=0")]
    [InlineData("count=201")]
    [InlineData("after=nothing")]
    [InlineData("after=-1_00000000000000000000000000000000")]
    [InlineData("type=x")]
    public async Task Wrong_values_are_rejected(string query) =>
        Assert.Equal(HttpStatusCode.BadRequest, (await api.Authenticated.GetAsync($"/api/transactions/search?{query}")).StatusCode);

    private static async Task<JsonElement> SearchAsync(HttpClient client, string query) =>
        await client.GetFromJsonAsync<JsonElement>($"/api/transactions/search?{query}");

    private static List<JsonElement> Items(JsonElement page) => [.. page.GetProperty("items").EnumerateArray()];
    private static decimal Amount(JsonElement movement) => movement.GetProperty("amount").GetDecimal();

    private static (int, decimal, decimal) Totals(JsonElement page)
    {
        var totals = page.GetProperty("totals");
        return (totals.GetProperty("count").GetInt32(), totals.GetProperty("income").GetDecimal(), totals.GetProperty("expense").GetDecimal());
    }

    private static async Task RecordAsync(HttpClient client, Guid accountId, Guid categoryId, decimal amount, string description, DateTime date, int type = 2) =>
        (await client.PostAsJsonAsync("/api/transactions", new { accountId, categoryId, amount, type, description, date })).EnsureSuccessStatusCode();
}
