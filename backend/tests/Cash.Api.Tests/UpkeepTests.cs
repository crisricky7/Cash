using System.Net;
using System.Net.Http.Json;
using System.Text.Json;

namespace Cash.Api.Tests;

[Collection(CashApiCollection.Name)]
public class UpkeepTests(CashApiFixture api)
{
    private static readonly DateTimeOffset Now = new(2026, 5, 10, 15, 0, 0, TimeSpan.Zero);

    [Fact]
    public async Task A_maintenance_moves_to_its_next_date_and_its_cost_is_recorded_once()
    {
        var home = api.ClientAt(await api.RegisterAsync("Owner"), Now);
        var accountId = await api.CreateAccountAsync(100m, home);
        var categoryId = await api.GetCategoryIdAsync(2, home);
        var id = Guid.NewGuid();
        var tank = new { id, title = " Water tank ", kind = 1, dueDate = "2026-05-08", everyMonths = 6, noticeDays = 7, note = "Roof" };
        (await home.PostAsJsonAsync("/api/upkeep", tank)).EnsureSuccessStatusCode();
        (await home.PostAsJsonAsync("/api/upkeep", tank)).EnsureSuccessStatusCode();
        var item = Assert.Single(await ListAsync(home));
        Assert.Equal(("Water tank", "2026-05-08", 6, 7, "Roof"), (Text(item, "title"), Text(item, "dueDate"), item.GetProperty("everyMonths").GetInt32(), item.GetProperty("noticeDays").GetInt32(), Text(item, "note")));

        var done = new { movementId = Guid.NewGuid(), dueDate = "2026-05-08", doneOn = "2026-05-09", nextDueDate = "2026-11-09", amount = 25m, accountId, categoryId };
        Assert.Equal(HttpStatusCode.NoContent, (await CompleteAsync(home, id, done)).StatusCode);
        Assert.Equal(HttpStatusCode.NoContent, (await CompleteAsync(home, id, done)).StatusCode);

        item = Assert.Single(await ListAsync(home));
        Assert.Equal(("2026-11-09", "2026-05-09"), (Text(item, "dueDate"), Text(item, "lastDoneOn")));
        Assert.Equal(75m, await api.GetBalanceAsync(accountId, home));
        var movement = Assert.Single((await home.GetFromJsonAsync<JsonElement>("/api/transactions/recent")).EnumerateArray());
        Assert.Equal(("Water tank", new DateTime(2026, 5, 9, 17, 0, 0, DateTimeKind.Utc)), (Text(movement, "description"), movement.GetProperty("date").GetDateTime()));
    }

    [Fact]
    public async Task Two_people_marking_the_same_maintenance_record_one_expense()
    {
        var home = api.ClientAt(await api.RegisterAsync("Owner"), Now);
        var accountId = await api.CreateAccountAsync(100m, home);
        var categoryId = await api.GetCategoryIdAsync(2, home);
        var id = await AddAsync(home);

        var answers = await Task.WhenAll(Enumerable.Range(0, 2).Select(_ => CompleteAsync(home, id,
            new { movementId = Guid.NewGuid(), dueDate = "2026-05-08", doneOn = "2026-05-10", nextDueDate = "2026-11-10", amount = 25m, accountId, categoryId })));

        Assert.Equal([HttpStatusCode.NoContent, HttpStatusCode.Conflict], answers.Select(a => a.StatusCode).Order());
        Assert.Equal(75m, await api.GetBalanceAsync(accountId, home));
    }

    [Fact]
    public async Task What_does_not_repeat_ends_without_a_date_and_a_failure_changes_nothing()
    {
        var home = api.ClientAt(await api.RegisterAsync("Owner"), Now);
        var id = await AddAsync(home);
        foreach (var wrong in new object[]
        {
            new { dueDate = "2026-05-08", doneOn = "2026-05-12" },
            new { dueDate = "2026-05-08", doneOn = "2026-05-10", nextDueDate = "2026-05-10" },
            new { dueDate = "2026-05-08", doneOn = "2026-05-10", amount = 5m },
            new { movementId = Guid.NewGuid(), dueDate = "2026-05-08", doneOn = "2026-05-10", amount = 0m, accountId = await api.CreateAccountAsync(9m, home), categoryId = await api.GetCategoryIdAsync(2, home) }
        })
            Assert.Equal(HttpStatusCode.BadRequest, (await CompleteAsync(home, id, wrong)).StatusCode);
        Assert.Equal("2026-05-08", Text(Assert.Single(await ListAsync(home)), "dueDate"));

        var done = new { dueDate = "2026-05-08", doneOn = "2026-05-10" };
        Assert.Equal(HttpStatusCode.NoContent, (await CompleteAsync(home, id, done)).StatusCode);
        Assert.Equal(HttpStatusCode.NoContent, (await CompleteAsync(home, id, done)).StatusCode);
        var item = Assert.Single(await ListAsync(home));
        Assert.Equal(JsonValueKind.Null, item.GetProperty("dueDate").ValueKind);
        // Its name can still be corrected without giving it a date.
        Assert.Equal(HttpStatusCode.NoContent, (await home.PutAsJsonAsync($"/api/upkeep/{id}", new { title = "Roof", kind = 1, lastDoneOn = "2026-05-10" })).StatusCode);
        // A form opened before it was done does not bring the old date back.
        Assert.Equal(HttpStatusCode.Conflict, (await home.PutAsJsonAsync($"/api/upkeep/{id}", new { title = "Attic", kind = 1, dueDate = "2026-05-08" })).StatusCode);
        item = Assert.Single(await ListAsync(home));
        Assert.Equal(("Roof", JsonValueKind.Null), (Text(item, "title"), item.GetProperty("dueDate").ValueKind));
    }

    [Fact]
    public async Task Wrong_values_are_rejected_and_other_households_cannot_touch_it()
    {
        var home = await api.RegisterAsync("Owner");
        var stranger = await api.RegisterAsync("Stranger");
        foreach (var wrong in new object[]
        {
            new { title = " ", kind = 1, dueDate = "2026-05-08" },
            new { title = "Roof", kind = 3, dueDate = "2026-05-08" },
            new { title = "Roof", kind = 1 },
            new { title = "Roof", kind = 1, dueDate = "2026-05-08", everyMonths = -1 },
            new { title = "Roof", kind = 1, dueDate = "2026-05-08", noticeDays = 366 },
            new { title = new string('a', 101), kind = 1, dueDate = "2026-05-08" }
        })
            Assert.Equal(HttpStatusCode.BadRequest, (await home.PostAsJsonAsync("/api/upkeep", wrong)).StatusCode);

        var id = await AddAsync(home);
        Assert.Empty(await ListAsync(stranger));
        Assert.Equal(HttpStatusCode.NotFound, (await stranger.PutAsJsonAsync($"/api/upkeep/{id}", new { title = "Mine", kind = 1, dueDate = "2026-05-08" })).StatusCode);
        Assert.Equal(HttpStatusCode.NotFound, (await CompleteAsync(stranger, id, new { dueDate = "2026-05-08", doneOn = "2026-05-09" })).StatusCode);
        Assert.Equal(HttpStatusCode.NotFound, (await stranger.DeleteAsync($"/api/upkeep/{id}")).StatusCode);
        Assert.Equal(HttpStatusCode.NoContent, (await home.DeleteAsync($"/api/upkeep/{id}")).StatusCode);
        Assert.Empty(await ListAsync(home));
    }

    private static async Task<Guid> AddAsync(HttpClient client)
    {
        var id = Guid.NewGuid();
        (await client.PostAsJsonAsync("/api/upkeep", new { id, title = "Roof", kind = 1, dueDate = "2026-05-08" })).EnsureSuccessStatusCode();
        return id;
    }

    private static Task<HttpResponseMessage> CompleteAsync(HttpClient client, Guid id, object body) => client.PostAsJsonAsync($"/api/upkeep/{id}/complete", body);
    private static async Task<List<JsonElement>> ListAsync(HttpClient client) => (await client.GetFromJsonAsync<JsonElement>("/api/upkeep")).EnumerateArray().ToList();
    private static string? Text(JsonElement item, string name) => item.GetProperty(name).GetString();
}
