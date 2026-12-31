using System.Net;
using System.Net.Http.Json;
using System.Text.Json;

namespace Cash.Api.Tests;

[Collection(CashApiCollection.Name)]
public class HouseholdTests(CashApiFixture api)
{
    [Fact]
    public async Task A_new_household_starts_with_empty_accounts_and_default_categories()
    {
        var client = await api.RegisterAsync("New Demo");

        var catalogs = await client.GetFromJsonAsync<JsonElement>("/api/catalogs");

        Assert.Equal(3, catalogs.GetProperty("accounts").GetArrayLength());
        Assert.All(catalogs.GetProperty("accounts").EnumerateArray(), a => Assert.Equal(0m, a.GetProperty("balance").GetDecimal()));
        Assert.Equal(7, catalogs.GetProperty("categories").GetArrayLength());
    }

    [Fact]
    public async Task Another_household_cannot_read_or_change_the_data()
    {
        var owner = await api.RegisterAsync("Owner Demo");
        var stranger = await api.RegisterAsync("Stranger Demo");
        var account = await api.CreateAccountAsync(100m, owner);
        var category = await api.GetCategoryIdAsync(2, owner);
        var strangerAccount = await api.CreateAccountAsync(100m, stranger);
        var strangerCategory = await api.GetCategoryIdAsync(2, stranger);
        var transaction = await CreatedIdAsync(await owner.PostAsJsonAsync("/api/transactions", Expense(account, category, 5m)));
        var bill = await CreatedIdAsync(await owner.PostAsJsonAsync("/api/bills", new { name = "Private bill", categoryId = category, amount = 10m, dueDayOfMonth = 5 }));
        var installment = await CreatedIdAsync(await owner.PostAsJsonAsync("/api/installments", new { cardName = "Card", description = "TV", totalAmount = 100m, totalInstallments = 3 }));
        var goal = await CreatedIdAsync(await owner.PostAsJsonAsync("/api/goals", new { title = "Trip", targetAmount = 100m, targetDate = "2030-01-01T00:00:00Z" }));

        var catalogs = await stranger.GetStringAsync("/api/catalogs");
        Assert.DoesNotContain(account.ToString(), catalogs);
        Assert.DoesNotContain(category.ToString(), catalogs);
        foreach (var url in new[] { "/api/transactions", "/api/bills", "/api/installments", "/api/goals" })
            Assert.Equal("[]", await stranger.GetStringAsync(url));
        Assert.Single((await stranger.GetStringAsync("/api/reports/export-csv")).Trim().Split('\n'));

        HttpResponseMessage[] attempts =
        [
            await stranger.PostAsJsonAsync("/api/transactions", Expense(account, strangerCategory, 5m)),
            await stranger.PostAsJsonAsync("/api/transactions", Expense(strangerAccount, category, 5m)),
            await api.TransferAsync(account, strangerAccount, 5m, stranger),
            await stranger.PostAsJsonAsync($"/api/bills/{bill}/pay", new { accountId = strangerAccount }),
            await stranger.PostAsJsonAsync($"/api/installments/{installment}/pay", new { accountId = strangerAccount, categoryId = strangerCategory }),
            await stranger.PostAsJsonAsync($"/api/goals/{goal}/contributions", new { amount = 5m }),
            await stranger.PutAsJsonAsync($"/api/catalogs/accounts/{account}", new { name = "Taken", accountType = "Banco" }),
            await stranger.PutAsJsonAsync($"/api/catalogs/accounts/{account}/due-date", new { dueDate = "2027-01-15" }),
            await stranger.DeleteAsync($"/api/transactions/{transaction}"),
            await stranger.DeleteAsync($"/api/catalogs/accounts/{account}"),
            await stranger.DeleteAsync($"/api/catalogs/categories/{category}"),
            await stranger.DeleteAsync($"/api/bills/{bill}"),
            await stranger.DeleteAsync($"/api/installments/{installment}"),
            await stranger.DeleteAsync($"/api/goals/{goal}")
        ];

        Assert.All(attempts, r => Assert.Equal(HttpStatusCode.NotFound, r.StatusCode));
        Assert.Equal(95m, await api.GetBalanceAsync(account, owner));
        Assert.Equal(100m, await api.GetBalanceAsync(strangerAccount, stranger));
    }

    [Fact]
    public async Task An_invited_person_shares_the_household_and_the_invitation_works_once()
    {
        var owner = await api.RegisterAsync("Owner Demo");
        var account = await api.CreateAccountAsync(100m, owner);
        var email = CashApiFixture.NewEmail();
        var token = await InviteAsync(owner, email);

        var member = await api.RegisterAsync("Member Demo", email, token);
        (await member.PostAsJsonAsync("/api/transactions", Expense(account, await api.GetCategoryIdAsync(2, member), 30m))).EnsureSuccessStatusCode();

        Assert.Equal(70m, await api.GetBalanceAsync(account, owner));
        var dashboard = await owner.GetFromJsonAsync<JsonElement>("/api/dashboard");
        Assert.Equal("Member Demo", dashboard.GetProperty("memberExpenses")[0].GetProperty("memberName").GetString());
        var family = await member.GetFromJsonAsync<JsonElement>("/api/family");
        Assert.Equal(2, family.GetProperty("members").GetArrayLength());
        Assert.False(family.GetProperty("isOwner").GetBoolean());
        Assert.Equal(HttpStatusCode.Forbidden, (await member.PostAsJsonAsync("/api/family/invitations", new { invitedName = "X", invitedEmail = CashApiFixture.NewEmail() })).StatusCode);
        Assert.Equal(HttpStatusCode.BadRequest, (await RegisterRawAsync(CashApiFixture.NewEmail(), invitationToken: token)).StatusCode);
    }

    [Fact]
    public async Task Simultaneous_invitations_cannot_exceed_the_household_limit()
    {
        var owner = await api.RegisterAsync("Owner Demo");

        var responses = await Task.WhenAll(Enumerable.Range(0, 12).Select(_ =>
            owner.PostAsJsonAsync("/api/family/invitations", new { invitedName = "X", invitedEmail = CashApiFixture.NewEmail() })));

        Assert.Equal(6, responses.Count(r => r.StatusCode == HttpStatusCode.OK));
        Assert.Equal(6, responses.Count(r => r.StatusCode == HttpStatusCode.Conflict));
    }

    [Fact]
    public async Task An_invitation_only_works_for_the_invited_email()
    {
        var token = await InviteAsync(await api.RegisterAsync("Owner Demo"), CashApiFixture.NewEmail());

        Assert.Equal(HttpStatusCode.BadRequest, (await RegisterRawAsync(CashApiFixture.NewEmail(), invitationToken: token)).StatusCode);
    }

    [Fact]
    public async Task Registration_ignores_a_role_sent_by_the_client()
    {
        var response = await RegisterRawAsync(CashApiFixture.NewEmail(), role: "SuperAdmin");
        var auth = await response.Content.ReadFromJsonAsync<JsonElement>();
        Assert.Equal("Usuario", auth.GetProperty("role").GetString());
    }

    [Fact]
    public async Task Login_works_and_expected_errors_have_their_own_status()
    {
        var email = CashApiFixture.NewEmail();
        (await RegisterRawAsync(email)).EnsureSuccessStatusCode();

        Assert.Equal(HttpStatusCode.OK, (await LoginAsync(email, Password)).StatusCode);
        Assert.Equal(HttpStatusCode.Unauthorized, (await LoginAsync(email, "wrong-password")).StatusCode);
        Assert.Equal(HttpStatusCode.Conflict, (await RegisterRawAsync(email)).StatusCode);
        Assert.Equal(HttpStatusCode.BadRequest, (await RegisterRawAsync(CashApiFixture.NewEmail(), password: "short")).StatusCode);
        Assert.Equal(HttpStatusCode.BadRequest, (await RegisterRawAsync("not-an-email")).StatusCode);
    }

    [Theory]
    [InlineData("/api/family")]
    [InlineData("/api/catalogs")]
    [InlineData("/api/transactions/recent")]
    [InlineData("/api/bills")]
    [InlineData("/api/reports/export-csv")]
    [InlineData("/api/export")]
    public async Task Household_data_requires_a_token(string url) =>
        Assert.Equal(HttpStatusCode.Unauthorized, (await api.Anonymous.GetAsync(url)).StatusCode);

    [Fact]
    public async Task Repeated_login_attempts_are_limited()
    {
        var client = api.CreateClientWithAuthLimit(3);

        var statuses = new List<HttpStatusCode>();
        for (var i = 0; i < 4; i++)
            statuses.Add((await client.PostAsJsonAsync("/api/auth/login", new { email = "x@example.com", password = "wrong" })).StatusCode);

        Assert.Equal([HttpStatusCode.Unauthorized, HttpStatusCode.Unauthorized, HttpStatusCode.Unauthorized, HttpStatusCode.TooManyRequests], statuses);
    }

    [Fact]
    public async Task The_health_check_reaches_the_database() =>
        Assert.Equal(HttpStatusCode.OK, (await api.Anonymous.GetAsync("/health")).StatusCode);

    private const string Password = "a-demo-password";

    private static object Expense(Guid accountId, Guid categoryId, decimal amount) => new { accountId, categoryId, amount, type = 2, description = "Demo" };

    private Task<HttpResponseMessage> LoginAsync(string email, string password) =>
        api.Anonymous.PostAsJsonAsync("/api/auth/login", new { email, password });

    private Task<HttpResponseMessage> RegisterRawAsync(string email, string password = Password, string? role = null, string? invitationToken = null) =>
        api.Anonymous.PostAsJsonAsync("/api/auth/register", new { fullName = "Demo", email, password, role, invitationToken });

    private static async Task<string> InviteAsync(HttpClient owner, string email)
    {
        var response = await owner.PostAsJsonAsync("/api/family/invitations", new { invitedName = "Member Demo", invitedEmail = email });
        response.EnsureSuccessStatusCode();
        return (await response.Content.ReadFromJsonAsync<JsonElement>()).GetProperty("invitationToken").GetString()!;
    }

    private static async Task<Guid> CreatedIdAsync(HttpResponseMessage response)
    {
        Assert.Equal(HttpStatusCode.Created, response.StatusCode);
        return (await response.Content.ReadFromJsonAsync<JsonElement>()).GetProperty("id").GetGuid();
    }
}
