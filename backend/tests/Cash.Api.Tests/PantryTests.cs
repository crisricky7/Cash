using System.Net;
using System.Net.Http.Json;
using System.Text.Json;

namespace Cash.Api.Tests;

[Collection(CashApiCollection.Name)]
public class PantryTests(CashApiFixture api)
{
    [Fact]
    public async Task Buying_something_fills_it_up_in_the_pantry()
    {
        var home = await api.RegisterAsync("Cook");
        var (sugar, rice, milk) = (await AddAsync(home, "Azúcar", "2026-03-01"), await AddAsync(home, "Arroz"), await AddAsync(home, "Leche", "2026-03-02"));
        foreach (var (id, level) in new[] { (sugar, 2), (rice, 1) })
            Assert.Equal(HttpStatusCode.NoContent, (await home.PutAsJsonAsync($"/api/pantry/{id}/level", new { level })).StatusCode);
        Assert.Equal([("Arroz", 1, null), ("Azúcar", 2, "2026-03-01"), ("Leche", 0, "2026-03-02")], await ListAsync(home));

        var items = new[] { Guid.NewGuid(), Guid.NewGuid() };
        foreach (var (id, name) in items.Zip(["AZUCAR", "leche"]))
            (await home.PostAsJsonAsync("/api/shopping", new { id, name })).EnsureSuccessStatusCode();
        var purchase = new { id = Guid.NewGuid(), accountId = await api.CreateAccountAsync(100m, home), categoryId = await api.GetCategoryIdAsync(2, home), amount = 4m, itemIds = items };
        (await home.PostAsJsonAsync("/api/shopping/checkout", purchase)).EnsureSuccessStatusCode();

        // The milk that was still there keeps its date.
        Assert.Equal([("Arroz", 1, null), ("Azúcar", 0, null), ("Leche", 0, "2026-03-02")], await ListAsync(home));

        // The answer of a purchase can get lost. Sending it again does not fill up what ran out later.
        (await home.PutAsJsonAsync($"/api/pantry/{sugar}/level", new { level = 2 })).EnsureSuccessStatusCode();
        (await home.PostAsJsonAsync("/api/shopping/checkout", purchase)).EnsureSuccessStatusCode();
        Assert.Equal(("Azúcar", 2, null), (await ListAsync(home))[1]);
    }

    [Fact]
    public async Task Each_product_is_once_and_only_its_household_can_change_it()
    {
        var home = await api.RegisterAsync("Cook");
        var stranger = await api.RegisterAsync("Stranger");
        var sugar = await AddAsync(home, "Azúcar");
        var rice = await AddAsync(home, "Arroz");

        Assert.Equal(sugar, await AddAsync(home, " azucar "));
        Assert.Equal(HttpStatusCode.Conflict, (await home.PutAsJsonAsync($"/api/pantry/{rice}", new { name = "AZÚCAR" })).StatusCode);
        Assert.Equal(HttpStatusCode.NoContent, (await home.PutAsJsonAsync($"/api/pantry/{rice}", new { name = "arroz", expiresOn = "2027-01-09" })).StatusCode);
        Assert.Equal(HttpStatusCode.BadRequest, (await home.PostAsJsonAsync("/api/pantry", new { name = " " })).StatusCode);
        Assert.Equal(HttpStatusCode.BadRequest, (await home.PutAsJsonAsync($"/api/pantry/{rice}/level", new { level = 7 })).StatusCode);

        Assert.Empty(await ListAsync(stranger));
        Assert.Equal(HttpStatusCode.NotFound, (await stranger.PutAsJsonAsync($"/api/pantry/{rice}", new { name = "x" })).StatusCode);
        Assert.Equal(HttpStatusCode.NotFound, (await stranger.PutAsJsonAsync($"/api/pantry/{rice}/level", new { level = 2 })).StatusCode);
        Assert.Equal(HttpStatusCode.NotFound, (await stranger.DeleteAsync($"/api/pantry/{rice}")).StatusCode);

        Assert.Equal(HttpStatusCode.NoContent, (await home.DeleteAsync($"/api/pantry/{sugar}")).StatusCode);
        Assert.Equal([("arroz", 0, "2027-01-09")], await ListAsync(home));

        // Also when several people add it at once.
        await Task.WhenAll(Enumerable.Range(0, 8).Select(_ => AddAsync(home, "Sal")));
        Assert.Equal(2, (await ListAsync(home)).Count);
    }

    private static async Task<Guid> AddAsync(HttpClient client, string name, string? expiresOn = null)
    {
        var answer = await client.PostAsJsonAsync("/api/pantry", new { id = Guid.NewGuid(), name, expiresOn });
        answer.EnsureSuccessStatusCode();
        return (await answer.Content.ReadFromJsonAsync<JsonElement>()).GetProperty("id").GetGuid();
    }

    private static async Task<List<(string?, int, string?)>> ListAsync(HttpClient client) =>
        [.. (await client.GetFromJsonAsync<JsonElement>("/api/pantry")).EnumerateArray()
            .Select(i => (i.GetProperty("name").GetString(), i.GetProperty("level").GetInt32(), i.GetProperty("expiresOn").GetString()))];
}
