using System.Net;
using System.Net.Http.Json;
using System.Text.Json;

namespace Cash.Api.Tests;

[Collection(CashApiCollection.Name)]
public class MoneyTests(CashApiFixture api)
{
    [Fact]
    public async Task Simultaneous_movements_are_all_counted()
    {
        var account = await api.CreateAccountAsync(100m);
        var category = await api.GetCategoryIdAsync(2);

        var responses = await Task.WhenAll(Enumerable.Range(0, 20).Select(_ => PostAsync(account, category, 1m)));

        Assert.All(responses, r => Assert.Equal(HttpStatusCode.Created, r.StatusCode));
        Assert.Equal(80m, await api.GetBalanceAsync(account));
    }

    [Fact]
    public async Task Deleting_movements_restores_the_balances()
    {
        var source = await api.CreateAccountAsync(100m);
        var destination = await api.CreateAccountAsync(0m);
        (await PostAsync(source, await api.GetCategoryIdAsync(2), 10.25m)).EnsureSuccessStatusCode();
        (await PostAsync(source, await api.GetCategoryIdAsync(1), 3m, type: 1)).EnsureSuccessStatusCode();
        (await api.TransferAsync(source, destination, 20m)).EnsureSuccessStatusCode();
        Assert.Equal(72.75m, await api.GetBalanceAsync(source));

        foreach (var movement in await MovementsAsync(await AccountNameAsync(source)))
            Assert.Equal(HttpStatusCode.NoContent, (await api.Authenticated.DeleteAsync($"/api/transactions/{movement}")).StatusCode);

        Assert.Equal(100m, await api.GetBalanceAsync(source));
        Assert.Equal(0m, await api.GetBalanceAsync(destination));
    }

    [Theory]
    [InlineData(-5, 2)]
    [InlineData(0, 2)]
    [InlineData(1.005, 2)]
    [InlineData(5, 3)] // A transfer needs two accounts
    [InlineData(5, 1)] // An expense category in an income
    public async Task Invalid_movements_are_rejected(decimal amount, int type)
    {
        var account = await api.CreateAccountAsync(100m);

        var response = await PostAsync(account, await api.GetCategoryIdAsync(2), amount, type);

        Assert.Equal(HttpStatusCode.BadRequest, response.StatusCode);
        Assert.Equal(100m, await api.GetBalanceAsync(account));
    }

    [Fact]
    public async Task Accounts_and_categories_with_movements_cannot_be_deleted()
    {
        var account = await api.CreateAccountAsync(100m);
        var category = await api.GetCategoryIdAsync(2);
        (await PostAsync(account, category, 1m)).EnsureSuccessStatusCode();
        var unused = await api.CreateAccountAsync(0m);

        Assert.Equal(HttpStatusCode.Conflict, (await api.Authenticated.DeleteAsync($"/api/catalogs/accounts/{account}")).StatusCode);
        Assert.Equal(HttpStatusCode.Conflict, (await api.Authenticated.DeleteAsync($"/api/catalogs/categories/{category}")).StatusCode);
        Assert.Equal(HttpStatusCode.NoContent, (await api.Authenticated.DeleteAsync($"/api/catalogs/accounts/{unused}")).StatusCode);
    }

    [Fact]
    public async Task A_bill_is_paid_once_a_month_and_deleting_its_movement_makes_it_pending()
    {
        var account = await api.CreateAccountAsync(100m);
        var bill = await CreateAsync("/api/bills", new { name = "Internet", categoryId = await api.GetCategoryIdAsync(2), amount = 30m, dueDayOfMonth = 5 });

        var payments = await Task.WhenAll(Enumerable.Range(0, 5).Select(_ => api.Authenticated.PostAsJsonAsync($"/api/bills/{bill}/pay", new { accountId = account })));

        var paid = Assert.Single(payments, r => r.StatusCode == HttpStatusCode.OK);
        Assert.All(payments.Where(r => r != paid), r => Assert.Equal(HttpStatusCode.Conflict, r.StatusCode));
        Assert.Equal(70m, await api.GetBalanceAsync(account));
        Assert.True(await IsPaidAsync(bill));

        var transaction = (await paid.Content.ReadFromJsonAsync<JsonElement>()).GetProperty("transactionId").GetGuid();
        (await api.Authenticated.DeleteAsync($"/api/transactions/{transaction}")).EnsureSuccessStatusCode();
        Assert.False(await IsPaidAsync(bill));
        Assert.Equal(100m, await api.GetBalanceAsync(account));
    }

    [Fact]
    public async Task Installment_payments_add_up_to_the_total()
    {
        var account = await api.CreateAccountAsync(100m);
        var categoryId = await api.GetCategoryIdAsync(2);
        var item = await CreateAsync("/api/installments", new { cardName = "Card", description = "TV", totalAmount = 100m, totalInstallments = 3 });
        Task<HttpResponseMessage> Pay() => api.Authenticated.PostAsJsonAsync($"/api/installments/{item}/pay", new { accountId = account, categoryId });

        (await Pay()).EnsureSuccessStatusCode();
        Assert.Equal(66.67m, await api.GetBalanceAsync(account));
        (await Pay()).EnsureSuccessStatusCode();
        var last = await Pay();
        Assert.Equal(0m, await api.GetBalanceAsync(account));
        Assert.Equal(HttpStatusCode.Conflict, (await Pay()).StatusCode);

        var transaction = (await last.Content.ReadFromJsonAsync<JsonElement>()).GetProperty("transactionId").GetGuid();
        (await api.Authenticated.DeleteAsync($"/api/transactions/{transaction}")).EnsureSuccessStatusCode();
        Assert.Equal(33.34m, await api.GetBalanceAsync(account));
        Assert.Equal(HttpStatusCode.OK, (await Pay()).StatusCode);
    }

    [Fact]
    public async Task Repaying_an_earlier_installment_charges_what_is_still_pending()
    {
        var account = await api.CreateAccountAsync(100m);
        var categoryId = await api.GetCategoryIdAsync(2);
        var item = await CreateAsync("/api/installments", new { cardName = "Card", description = "Desk", totalAmount = 100m, totalInstallments = 3 });
        Task<HttpResponseMessage> Pay() => api.Authenticated.PostAsJsonAsync($"/api/installments/{item}/pay", new { accountId = account, categoryId });
        var first = (await (await Pay()).Content.ReadFromJsonAsync<JsonElement>()).GetProperty("transactionId").GetGuid();
        (await Pay()).EnsureSuccessStatusCode();
        (await Pay()).EnsureSuccessStatusCode();

        (await api.Authenticated.DeleteAsync($"/api/transactions/{first}")).EnsureSuccessStatusCode();
        (await Pay()).EnsureSuccessStatusCode();

        Assert.Equal(0m, await api.GetBalanceAsync(account));
    }

    [Fact]
    public async Task Small_installments_never_reach_zero_and_still_add_up()
    {
        var account = await api.CreateAccountAsync(1.50m);
        var categoryId = await api.GetCategoryIdAsync(2);
        object Plan(decimal total) => new { cardName = "Card", description = "Small", totalAmount = total, totalInstallments = 120, paidInstallments = 110 };
        Assert.Equal(HttpStatusCode.BadRequest, (await api.Authenticated.PostAsJsonAsync("/api/installments", Plan(1m))).StatusCode);
        var item = await CreateAsync("/api/installments", Plan(1.50m));

        for (var i = 0; i < 10; i++)
            (await api.Authenticated.PostAsJsonAsync($"/api/installments/{item}/pay", new { accountId = account, categoryId })).EnsureSuccessStatusCode();

        var plan = (await api.Authenticated.GetFromJsonAsync<JsonElement>("/api/installments")).EnumerateArray().Single(p => p.GetProperty("id").GetGuid() == item);
        Assert.Equal(1.50m, plan.GetProperty("paidAmount").GetDecimal());
        Assert.Equal(120, plan.GetProperty("paidInstallments").GetInt32());
    }

    [Fact]
    public async Task Renaming_an_account_keeps_its_balance_and_names_are_unique()
    {
        var account = await api.CreateAccountAsync(40m);
        var other = await api.CreateAccountAsync(0m);
        var url = $"/api/catalogs/accounts/{account}";
        var name = $"Renamed {Guid.NewGuid():N}";

        Assert.Equal(HttpStatusCode.NoContent, (await api.Authenticated.PutAsJsonAsync(url, new { name, accountType = "Ahorro" })).StatusCode);
        Assert.Equal(40m, await api.GetBalanceAsync(account));
        Assert.Equal(HttpStatusCode.NoContent, (await api.Authenticated.PutAsJsonAsync(url, new { name, accountType = "Ahorro", balance = 55m })).StatusCode);
        Assert.Equal(55m, await api.GetBalanceAsync(account));
        Assert.Equal(HttpStatusCode.Conflict, (await api.Authenticated.PutAsJsonAsync($"/api/catalogs/accounts/{other}", new { name = name.ToUpperInvariant(), accountType = "Banco" })).StatusCode);
    }

    [Fact]
    public async Task A_loan_date_can_be_set_kept_and_removed()
    {
        var name = $"Rosa {Guid.NewGuid():N}";
        var created = await api.Authenticated.PostAsJsonAsync("/api/catalogs/accounts", new { name, accountType = "Préstamo", initialBalance = -30m, dueDate = "2027-01-15" });
        var url = $"/api/catalogs/accounts/{(await created.Content.ReadFromJsonAsync<JsonElement>()).GetProperty("id").GetGuid()}";
        async Task<string?> DueDateAsync() =>
            (await api.Authenticated.GetFromJsonAsync<JsonElement>("/api/catalogs")).GetProperty("accounts").EnumerateArray()
                .Single(a => a.GetProperty("name").GetString() == name).GetProperty("dueDate").GetString();

        Assert.Equal("2027-01-15", await DueDateAsync());
        (await api.Authenticated.PutAsJsonAsync($"{url}/due-date", new { dueDate = "2027-02-28" })).EnsureSuccessStatusCode();
        (await api.Authenticated.PutAsJsonAsync(url, new { name, accountType = "Préstamo", balance = -20m })).EnsureSuccessStatusCode();
        Assert.Equal("2027-02-28", await DueDateAsync());
        (await api.Authenticated.PutAsJsonAsync($"{url}/due-date", new { dueDate = (string?)null })).EnsureSuccessStatusCode();
        Assert.Null(await DueDateAsync());
    }

    [Fact]
    public async Task Goal_contributions_do_not_change_balances()
    {
        var goal = await CreateAsync("/api/goals", new { title = "Trip", targetAmount = 500m, targetDate = "2030-01-01T00:00:00-05:00", currentAmount = 10m });
        var before = await api.Authenticated.GetFromJsonAsync<JsonElement>("/api/dashboard");

        var response = await api.Authenticated.PostAsJsonAsync($"/api/goals/{goal}/contributions", new { amount = 15m });

        Assert.Equal(25m, (await response.Content.ReadFromJsonAsync<JsonElement>()).GetProperty("currentAmount").GetDecimal());
        var after = await api.Authenticated.GetFromJsonAsync<JsonElement>("/api/dashboard");
        Assert.Equal(before.GetProperty("totalBalance").GetDecimal(), after.GetProperty("totalBalance").GetDecimal());
    }

    [Fact]
    public async Task A_movement_late_on_the_last_day_belongs_to_that_month()
    {
        var client = await api.RegisterAsync("Month Demo");
        var body = new { accountId = await api.CreateAccountAsync(0m, client), categoryId = await api.GetCategoryIdAsync(2, client), amount = 9m, type = 2, description = "Dinner", date = "2026-01-31T21:00:00-05:00" };
        (await client.PostAsJsonAsync("/api/transactions", body)).EnsureSuccessStatusCode();

        async Task<decimal> ExpenseAsync(int month) =>
            (await client.GetFromJsonAsync<JsonElement>($"/api/dashboard?year=2026&month={month}")).GetProperty("monthlyExpense").GetDecimal();

        Assert.Equal(9m, await ExpenseAsync(1));
        Assert.Equal(0m, await ExpenseAsync(2));
        Assert.Contains("2026-01-31,GASTO", await client.GetStringAsync("/api/reports/export-csv"));
        Assert.Equal(HttpStatusCode.BadRequest, (await client.GetAsync("/api/dashboard?month=13")).StatusCode);
    }

    private Task<HttpResponseMessage> PostAsync(Guid accountId, Guid categoryId, decimal amount, int type = 2) =>
        api.Authenticated.PostAsJsonAsync("/api/transactions", new { accountId, categoryId, amount, type, description = "Demo" });

    private async Task<Guid> CreateAsync(string url, object body)
    {
        var response = await api.Authenticated.PostAsJsonAsync(url, body);
        Assert.Equal(HttpStatusCode.Created, response.StatusCode);
        return (await response.Content.ReadFromJsonAsync<JsonElement>()).GetProperty("id").GetGuid();
    }

    private async Task<bool> IsPaidAsync(Guid bill) =>
        (await api.Authenticated.GetFromJsonAsync<JsonElement>("/api/bills")).EnumerateArray()
            .Single(b => b.GetProperty("id").GetGuid() == bill).GetProperty("isPaidThisMonth").GetBoolean();

    private async Task<string> AccountNameAsync(Guid id) =>
        (await api.Authenticated.GetFromJsonAsync<JsonElement>("/api/catalogs")).GetProperty("accounts").EnumerateArray()
            .Single(a => a.GetProperty("id").GetGuid() == id).GetProperty("name").GetString()!;

    private async Task<List<Guid>> MovementsAsync(string accountName) =>
        (await api.Authenticated.GetFromJsonAsync<JsonElement>("/api/transactions")).EnumerateArray()
            .Where(t => t.GetProperty("accountName").GetString() == accountName).Select(t => t.GetProperty("id").GetGuid()).ToList();
}
