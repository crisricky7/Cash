using System.Net;
using System.Net.Http.Json;
using System.Text.Json;

namespace Cash.Api.Tests;

[Collection(CashApiCollection.Name)]
public class EditingTests(CashApiFixture api)
{
    [Fact]
    public async Task Editing_a_movement_moves_the_balances()
    {
        var home = await api.RegisterAsync("Editor");
        var (first, second) = (await api.CreateAccountAsync(100m, home), await api.CreateAccountAsync(100m, home));
        var categoryId = await api.GetCategoryIdAsync(2, home);
        var id = await RecordAsync(home, first, categoryId, 10m);

        Assert.Equal(HttpStatusCode.NoContent, (await EditAsync(home, id, new { accountId = second, categoryId, amount = 25.5m, description = "Fixed", date = DateTime.UtcNow })).StatusCode);

        Assert.Equal(100m, await api.GetBalanceAsync(first, home));
        Assert.Equal(74.5m, await api.GetBalanceAsync(second, home));
        var movement = Assert.Single(await ListAsync(home, "/api/transactions/recent"));
        Assert.Equal("Fixed", movement.GetProperty("description").GetString());

        (await home.DeleteAsync($"/api/transactions/{id}")).EnsureSuccessStatusCode();
        Assert.Equal(100m, await api.GetBalanceAsync(second, home));
    }

    [Fact]
    public async Task Editing_a_transfer_can_swap_its_accounts()
    {
        var home = await api.RegisterAsync("Editor");
        var (first, second) = (await api.CreateAccountAsync(100m, home), await api.CreateAccountAsync(100m, home));
        (await api.TransferAsync(first, second, 30m, home)).EnsureSuccessStatusCode();
        var id = Assert.Single(await ListAsync(home, "/api/transactions/recent")).GetProperty("id").GetGuid();

        (await EditAsync(home, id, new { accountId = second, destinationAccountId = first, amount = 5m, date = DateTime.UtcNow })).EnsureSuccessStatusCode();

        Assert.Equal(105m, await api.GetBalanceAsync(first, home));
        Assert.Equal(95m, await api.GetBalanceAsync(second, home));
        Assert.Equal(HttpStatusCode.BadRequest, (await EditAsync(home, id, new { accountId = first, destinationAccountId = first, amount = 5m, date = DateTime.UtcNow })).StatusCode);
    }

    [Fact]
    public async Task Simultaneous_edits_and_a_deletion_leave_the_right_balance()
    {
        var home = await api.RegisterAsync("Editor");
        var accountId = await api.CreateAccountAsync(100m, home);
        var categoryId = await api.GetCategoryIdAsync(2, home);
        var id = await RecordAsync(home, accountId, categoryId, 10m);

        await Task.WhenAll(Enumerable.Range(1, 10).Select(i => EditAsync(home, id, new { accountId, categoryId, amount = i, date = DateTime.UtcNow })));
        var amount = Assert.Single(await ListAsync(home, "/api/transactions/recent")).GetProperty("amount").GetDecimal();
        Assert.Equal(100m - amount, await api.GetBalanceAsync(accountId, home));

        await Task.WhenAll(EditAsync(home, id, new { accountId, categoryId, amount = 50m, date = DateTime.UtcNow }), home.DeleteAsync($"/api/transactions/{id}"));
        Assert.Equal(100m, await api.GetBalanceAsync(accountId, home));
    }

    [Fact]
    public async Task Payments_keep_what_their_bill_or_installment_depends_on()
    {
        var home = await api.RegisterAsync("Editor");
        var accountId = await api.CreateAccountAsync(100m, home);
        var categoryId = await api.GetCategoryIdAsync(2, home);
        var bill = await CreateAsync(home, "/api/bills", new { name = "Internet", categoryId, amount = 30m, dueDayOfMonth = 5 });
        var item = await CreateAsync(home, "/api/installments", new { cardName = "Card", description = "TV", totalAmount = 20m, totalInstallments = 2 });
        var billPayment = await PayAsync(home, $"/api/bills/{bill}/pay", new { accountId });
        var quota = await PayAsync(home, $"/api/installments/{item}/pay", new { accountId, categoryId });

        Assert.Equal(HttpStatusCode.Conflict, (await EditAsync(home, billPayment, new { accountId, categoryId, amount = 30m, date = DateTime.UtcNow.AddMonths(-2) })).StatusCode);
        Assert.Equal(HttpStatusCode.Conflict, (await EditAsync(home, quota, new { accountId, categoryId, amount = 11m, date = DateTime.UtcNow })).StatusCode);
        Assert.Equal(60m, await api.GetBalanceAsync(accountId, home));

        (await EditAsync(home, billPayment, new { accountId, categoryId, amount = 32m, date = DateTime.UtcNow })).EnsureSuccessStatusCode();
        Assert.Equal(58m, await api.GetBalanceAsync(accountId, home));
    }

    [Fact]
    public async Task A_recorded_movement_can_pay_a_bill()
    {
        var home = await api.RegisterAsync("Editor");
        var accountId = await api.CreateAccountAsync(100m, home);
        var categoryId = await api.GetCategoryIdAsync(2, home);
        var power = await CreateAsync(home, "/api/bills", new { name = "Power", categoryId, amount = 40m, dueDayOfMonth = 5 });
        var water = await CreateAsync(home, "/api/bills", new { name = "Water", categoryId, amount = 10m, dueDayOfMonth = 5 });
        async Task<bool> IsPaidAsync(Guid bill) => (await ListAsync(home, "/api/bills")).Single(b => b.GetProperty("id").GetGuid() == bill).GetProperty("isPaidThisMonth").GetBoolean();
        Task<HttpResponseMessage> LinkAsync(Guid bill, Guid transactionId, HttpClient? client = null) => (client ?? home).PostAsJsonAsync($"/api/bills/{bill}/payments", new { transactionId });

        // Sent twice by the app, and by a second person who also saw it in the bank.
        var id = Guid.NewGuid();
        foreach (var _ in new[] { 1, 2 }) await CreateAsync(home, "/api/transactions", new { id, accountId, categoryId, amount = 41.2m, type = 2, billId = power });
        var other = await CreateAsync(home, "/api/transactions", new { accountId, categoryId, amount = 1m, type = 2, billId = power });
        Assert.True(await IsPaidAsync(power));
        Assert.Equal(57.8m, await api.GetBalanceAsync(accountId, home));

        Assert.Equal(HttpStatusCode.Conflict, (await LinkAsync(power, other)).StatusCode);
        Assert.Equal(HttpStatusCode.Conflict, (await LinkAsync(water, id)).StatusCode);
        var income = await RecordAsync(home, accountId, await api.GetCategoryIdAsync(1, home), 10m, type: 1);
        Assert.Equal(HttpStatusCode.Conflict, (await LinkAsync(water, income)).StatusCode);
        Assert.Equal(HttpStatusCode.NotFound, (await LinkAsync(water, other, await api.RegisterAsync("Stranger"))).StatusCode);
        Assert.Equal(HttpStatusCode.NoContent, (await LinkAsync(water, other)).StatusCode);
        Assert.True(await IsPaidAsync(water));

        // A movement from another month pays that month.
        (await home.DeleteAsync($"/api/transactions/{other}")).EnsureSuccessStatusCode();
        await LinkAsync(water, await RecordAsync(home, accountId, categoryId, 9m, DateTime.UtcNow.AddDays(-40)));
        Assert.False(await IsPaidAsync(water));
    }

    [Fact]
    public async Task A_recurring_income_is_received_once_a_month()
    {
        var home = await api.RegisterAsync("Editor");
        var accountId = await api.CreateAccountAsync(100m, home);
        var (income, expense) = (await api.GetCategoryIdAsync(1, home), await api.GetCategoryIdAsync(2, home));
        var salary = await CreateAsync(home, "/api/bills", new { name = "Salary", categoryId = income, amount = 900m, dueDayOfMonth = 30 });

        Assert.Equal(HttpStatusCode.BadRequest, (await home.PostAsJsonAsync($"/api/bills/{salary}/pay", new { accountId, categoryId = expense })).StatusCode);
        var payment = await PayAsync(home, $"/api/bills/{salary}/pay", new { accountId, amount = 950m });
        Assert.Equal(1050m, await api.GetBalanceAsync(accountId, home));
        Assert.Equal(HttpStatusCode.Conflict, (await home.PostAsJsonAsync($"/api/bills/{salary}/pay", new { accountId })).StatusCode);
        Assert.Equal(HttpStatusCode.BadRequest, (await home.PutAsJsonAsync($"/api/bills/{salary}", new { name = "Salary", categoryId = expense, amount = 900m, dueDayOfMonth = 30 })).StatusCode);

        (await home.DeleteAsync($"/api/transactions/{payment}")).EnsureSuccessStatusCode();
        Assert.Equal(100m, await api.GetBalanceAsync(accountId, home));
        Assert.False(Assert.Single(await ListAsync(home, "/api/bills")).GetProperty("isPaidThisMonth").GetBoolean());
    }

    [Fact]
    public async Task Another_household_cannot_edit()
    {
        var home = await api.RegisterAsync("Editor");
        var other = await api.RegisterAsync("Other");
        var accountId = await api.CreateAccountAsync(100m, home);
        var categoryId = await api.GetCategoryIdAsync(2, home);
        var id = await RecordAsync(home, accountId, categoryId, 10m);
        var bill = await CreateAsync(home, "/api/bills", new { name = "Internet", categoryId, amount = 30m, dueDayOfMonth = 5 });
        var goal = await CreateAsync(home, "/api/goals", new { title = "Trip", targetAmount = 50m, targetDate = DateTime.UtcNow.AddYears(1) });
        var otherAccount = await api.CreateAccountAsync(0m, other);

        Assert.All(new[]
        {
            await EditAsync(other, id, new { accountId = otherAccount, categoryId = await api.GetCategoryIdAsync(2, other), amount = 1m, date = DateTime.UtcNow }),
            await EditAsync(home, id, new { accountId = otherAccount, categoryId, amount = 1m, date = DateTime.UtcNow }),
            await other.PutAsJsonAsync($"/api/catalogs/categories/{categoryId}", new { name = "Mine", monthlyBudget = 1m }),
            await other.PutAsJsonAsync($"/api/bills/{bill}", new { name = "Mine", categoryId = await api.GetCategoryIdAsync(2, other), amount = 1m, dueDayOfMonth = 1 }),
            await other.PutAsJsonAsync($"/api/goals/{goal}", new { title = "Mine", targetAmount = 1m, targetDate = DateTime.UtcNow })
        }, r => Assert.Equal(HttpStatusCode.NotFound, r.StatusCode));
        Assert.Equal(90m, await api.GetBalanceAsync(accountId, home));
    }

    [Fact]
    public async Task A_bill_can_repeat_once_a_year()
    {
        var home = await api.RegisterAsync("Editor");
        var categoryId = await api.GetCategoryIdAsync(2, home);
        async Task<(int, int)> FrequencyAsync()
        {
            var saved = Assert.Single(await ListAsync(home, "/api/bills"));
            return (saved.GetProperty("everyMonths").GetInt32(), saved.GetProperty("dueMonth").GetInt32());
        }
        var bill = await CreateAsync(home, "/api/bills", new { name = "Insurance", categoryId, amount = 240m, dueDayOfMonth = 15, everyMonths = 12, dueMonth = 3 });
        Assert.Equal((12, 3), await FrequencyAsync());

        // An app from before this existed edits the bill without changing when it is due.
        (await home.PutAsJsonAsync($"/api/bills/{bill}", new { name = "Insurance", categoryId, amount = 250m, dueDayOfMonth = 15 })).EnsureSuccessStatusCode();
        Assert.Equal((12, 3), await FrequencyAsync());
        (await home.PutAsJsonAsync($"/api/bills/{bill}", new { name = "Insurance", categoryId, amount = 250m, dueDayOfMonth = 15, everyMonths = 6, dueMonth = 4 })).EnsureSuccessStatusCode();
        Assert.Equal((6, 4), await FrequencyAsync());
        foreach (var (everyMonths, dueMonth) in new[] { (5, 1), (0, 1), (12, 13) })
            Assert.Equal(HttpStatusCode.BadRequest, (await home.PostAsJsonAsync("/api/bills", new { name = "Bad", categoryId, amount = 1m, dueDayOfMonth = 1, everyMonths, dueMonth })).StatusCode);
    }

    [Fact]
    public async Task Categories_bills_and_goals_can_be_edited()
    {
        var home = await api.RegisterAsync("Editor");
        var categoryId = await api.GetCategoryIdAsync(2, home);
        var bill = await CreateAsync(home, "/api/bills", new { name = "Internet", categoryId, amount = 30m, dueDayOfMonth = 5 });
        var goal = await CreateAsync(home, "/api/goals", new { title = "Trip", targetAmount = 50m, targetDate = DateTime.UtcNow.AddYears(1), currentAmount = 20m });

        (await home.PutAsJsonAsync($"/api/catalogs/categories/{categoryId}", new { name = "Food", monthlyBudget = 321m })).EnsureSuccessStatusCode();
        (await home.PutAsJsonAsync($"/api/bills/{bill}", new { name = "Fiber", categoryId, amount = 35m, dueDayOfMonth = 9 })).EnsureSuccessStatusCode();
        (await home.PutAsJsonAsync($"/api/goals/{goal}", new { title = "Beach", targetAmount = 80m, targetDate = DateTime.UtcNow.AddYears(1) })).EnsureSuccessStatusCode();

        var category = (await home.GetFromJsonAsync<JsonElement>("/api/catalogs")).GetProperty("categories").EnumerateArray().Single(c => c.GetProperty("id").GetGuid() == categoryId);
        Assert.Equal(("Food", 321m), (category.GetProperty("name").GetString(), category.GetProperty("monthlyBudget").GetDecimal()));
        var edited = Assert.Single(await ListAsync(home, "/api/bills"));
        Assert.Equal(("Fiber", 35m, 9), (edited.GetProperty("name").GetString(), edited.GetProperty("amount").GetDecimal(), edited.GetProperty("dueDayOfMonth").GetInt32()));
        var saved = Assert.Single(await ListAsync(home, "/api/goals"));
        Assert.Equal(("Beach", 80m, 20m), (saved.GetProperty("title").GetString(), saved.GetProperty("targetAmount").GetDecimal(), saved.GetProperty("currentAmount").GetDecimal()));

        // Keeping its own name is fine, taking another category's is not.
        (await home.PutAsJsonAsync($"/api/catalogs/categories/{categoryId}", new { name = "food", monthlyBudget = 0m })).EnsureSuccessStatusCode();
        await CreateAsync(home, "/api/catalogs/categories", new { name = "Pets", type = 2, monthlyBudget = 0m });
        Assert.Equal(HttpStatusCode.Conflict, (await home.PutAsJsonAsync($"/api/catalogs/categories/{categoryId}", new { name = "Pets", monthlyBudget = 0m })).StatusCode);
    }

    [Fact]
    public async Task Months_are_summed_by_local_date()
    {
        var home = await api.RegisterAsync("Editor");
        var accountId = await api.CreateAccountAsync(1000m, home);
        var categoryId = await api.GetCategoryIdAsync(2, home);
        var local = DateTime.UtcNow.AddHours(-5);
        // 02:00 UTC on the first day is still the previous month in Ecuador.
        var firstDay = new DateTime(local.Year, local.Month, 1, 2, 0, 0, DateTimeKind.Utc);
        await RecordAsync(home, accountId, categoryId, 40m, firstDay);
        await RecordAsync(home, accountId, categoryId, 5m, firstDay.AddHours(4));
        await RecordAsync(home, accountId, await api.GetCategoryIdAsync(1, home), 700m, firstDay.AddHours(4), type: 1);
        (await api.TransferAsync(accountId, await api.CreateAccountAsync(0m, home), 9m, home)).EnsureSuccessStatusCode();

        var months = await ListAsync(home, "/api/reports/months?count=3");

        Assert.Equal([0m, 40m, 5m], months.Select(m => m.GetProperty("expense").GetDecimal()));
        Assert.Equal([0m, 0m, 700m], months.Select(m => m.GetProperty("income").GetDecimal()));
        Assert.Equal([0, 0, 1], months.Select(m => m.GetProperty("small").GetProperty("count").GetInt32()));
        Assert.Equal(40m, Assert.Single(months[1].GetProperty("categories").EnumerateArray().ToList()).GetProperty("total").GetDecimal());
        Assert.Equal((local.Year, local.Month), (months[2].GetProperty("year").GetInt32(), months[2].GetProperty("month").GetInt32()));
        Assert.Equal(HttpStatusCode.BadRequest, (await home.GetAsync("/api/reports/months?count=99")).StatusCode);
    }

    private static Task<HttpResponseMessage> EditAsync(HttpClient client, Guid id, object body) => client.PutAsJsonAsync($"/api/transactions/{id}", body);

    private static async Task<Guid> RecordAsync(HttpClient client, Guid accountId, Guid categoryId, decimal amount, DateTime? date = null, int type = 2) =>
        await CreateAsync(client, "/api/transactions", new { accountId, categoryId, amount, type, date });

    private static async Task<Guid> CreateAsync(HttpClient client, string path, object body)
    {
        var response = await client.PostAsJsonAsync(path, body);
        response.EnsureSuccessStatusCode();
        return (await response.Content.ReadFromJsonAsync<JsonElement>()).GetProperty("id").GetGuid();
    }

    private static async Task<Guid> PayAsync(HttpClient client, string path, object body)
    {
        var response = await client.PostAsJsonAsync(path, body);
        response.EnsureSuccessStatusCode();
        return (await response.Content.ReadFromJsonAsync<JsonElement>()).GetProperty("transactionId").GetGuid();
    }

    private static async Task<List<JsonElement>> ListAsync(HttpClient client, string path) => (await client.GetFromJsonAsync<List<JsonElement>>(path))!;
}
