using System.Net;
using System.Net.Http.Json;
using System.Text.Json;

namespace Cash.Api.Tests;

[Collection(CashApiCollection.Name)]
public class ShoppingTests(CashApiFixture api)
{
    [Fact]
    public async Task Bought_items_become_one_expense_and_a_suggestion()
    {
        var home = await api.RegisterAsync("Shopper");
        var accountId = await api.CreateAccountAsync(100m, home);
        var categoryId = await api.GetCategoryIdAsync(2, home);
        var (rice, milk, soap) = (Guid.NewGuid(), Guid.NewGuid(), Guid.NewGuid());
        await AddAsync(home, rice, "Rice", "2 kg", 3.5m);
        await AddAsync(home, rice, "Rice", "2 kg", 3.5m);
        await AddAsync(home, milk, "Milk");
        await AddAsync(home, soap, "Soap");
        (await home.PutAsJsonAsync($"/api/shopping/{milk}", new { name = "Milk", quantity = "1 l", price = 1.1m })).EnsureSuccessStatusCode();
        (await home.PutAsJsonAsync($"/api/shopping/{milk}/checked", new { isChecked = true })).EnsureSuccessStatusCode();
        Assert.Equal([false, true, false], (await ListAsync(home, "items")).Select(i => i.GetProperty("isChecked").GetBoolean()));

        var purchase = new { id = Guid.NewGuid(), accountId, categoryId, amount = 4.6m, itemIds = new[] { rice, milk } };
        Assert.Equal(HttpStatusCode.OK, (await home.PostAsJsonAsync("/api/shopping/checkout", purchase)).StatusCode);
        Assert.Equal(HttpStatusCode.OK, (await home.PostAsJsonAsync("/api/shopping/checkout", purchase)).StatusCode);

        Assert.Equal(95.4m, await api.GetBalanceAsync(accountId, home));
        Assert.Equal("Soap", Assert.Single(await ListAsync(home, "items")).GetProperty("name").GetString());
        Assert.Equal([1.1m, 3.5m], (await ListAsync(home, "frequent")).Select(i => i.GetProperty("price").GetDecimal()).Order());
        Assert.Equal(HttpStatusCode.NotFound, (await home.PutAsJsonAsync($"/api/shopping/{milk}/checked", new { isChecked = false })).StatusCode);
        Assert.Equal(HttpStatusCode.NotFound, (await home.DeleteAsync($"/api/shopping/{milk}")).StatusCode);
    }

    [Fact]
    public async Task Two_people_paying_for_the_same_items_record_one_expense()
    {
        var home = await api.RegisterAsync("Shopper");
        var accountId = await api.CreateAccountAsync(100m, home);
        var categoryId = await api.GetCategoryIdAsync(2, home);
        var (rice, milk) = (Guid.NewGuid(), Guid.NewGuid());
        await AddAsync(home, rice, "Rice");
        await AddAsync(home, milk, "Milk");

        var answers = await Task.WhenAll(new[] { new[] { rice, milk }, [milk, rice] }.Select(itemIds =>
            home.PostAsJsonAsync("/api/shopping/checkout", new { id = Guid.NewGuid(), accountId, categoryId, amount = 5m, itemIds })));

        Assert.Equal([HttpStatusCode.OK, HttpStatusCode.Conflict], answers.Select(a => a.StatusCode).Order());
        Assert.Equal(95m, await api.GetBalanceAsync(accountId, home));

        // The same purchase sent twice at once is one purchase, not a conflict.
        var soap = Guid.NewGuid();
        await AddAsync(home, soap, "Soap");
        var purchase = new { id = Guid.NewGuid(), accountId, categoryId, amount = 2m, itemIds = new[] { soap } };
        answers = await Task.WhenAll(home.PostAsJsonAsync("/api/shopping/checkout", purchase), home.PostAsJsonAsync("/api/shopping/checkout", purchase));

        Assert.All(answers, a => Assert.Equal(HttpStatusCode.OK, a.StatusCode));
        Assert.Equal(93m, await api.GetBalanceAsync(accountId, home));
    }

    [Fact]
    public async Task A_failed_purchase_keeps_the_list_and_other_households_cannot_touch_it()
    {
        var home = await api.RegisterAsync("Shopper");
        var stranger = await api.RegisterAsync("Stranger");
        var rice = Guid.NewGuid();
        await AddAsync(home, rice, "Rice");
        var (accountId, categoryId) = (await api.CreateAccountAsync(100m, home), await api.GetCategoryIdAsync(2, home));

        Assert.Equal(HttpStatusCode.BadRequest, (await home.PostAsJsonAsync("/api/shopping/checkout", new { id = Guid.NewGuid(), accountId, categoryId, amount = 0m, itemIds = new[] { rice } })).StatusCode);
        Assert.Equal(HttpStatusCode.BadRequest, (await home.PostAsJsonAsync("/api/shopping", new { name = " " })).StatusCode);
        Assert.Empty(await ListAsync(stranger, "items"));
        Assert.Equal(HttpStatusCode.NotFound, (await stranger.DeleteAsync($"/api/shopping/{rice}")).StatusCode);
        Assert.Equal(HttpStatusCode.Conflict, (await stranger.PostAsJsonAsync("/api/shopping/checkout",
            new { id = Guid.NewGuid(), accountId = await api.CreateAccountAsync(9m, stranger), categoryId = await api.GetCategoryIdAsync(2, stranger), amount = 1m, itemIds = new[] { rice } })).StatusCode);
        Assert.Single(await ListAsync(home, "items"));
    }

    private static async Task AddAsync(HttpClient client, Guid id, string name, string? quantity = null, decimal? price = null) =>
        (await client.PostAsJsonAsync("/api/shopping", new { id, name, quantity, price })).EnsureSuccessStatusCode();

    private static async Task<List<JsonElement>> ListAsync(HttpClient client, string part) =>
        (await client.GetFromJsonAsync<JsonElement>("/api/shopping")).GetProperty(part).EnumerateArray().ToList();
}
