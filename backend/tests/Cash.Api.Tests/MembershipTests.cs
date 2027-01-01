using System.Net;
using System.Net.Http.Json;
using System.Text.Json;
using System.Text.RegularExpressions;
using Cash.Application.Features.Households;
using Cash.Domain.Entities;
using Cash.Domain.Enums;
using Cash.Infrastructure.Persistence;
using Microsoft.EntityFrameworkCore;
using Microsoft.Extensions.DependencyInjection;

namespace Cash.Api.Tests;

/// <summary>Leaving and changing households, forgotten passwords, and data that arrives from a device.</summary>
[Collection(CashApiCollection.Name)]
public sealed class MembershipTests(CashApiFixture api)
{
    private const string Password = "a-demo-password";

    [Fact]
    public async Task A_removed_person_loses_access_but_their_movements_stay()
    {
        var owner = await RegisterAsync();
        var member = await RegisterAsync(await InviteAsync(owner));
        var account = await api.CreateAccountAsync(100m, owner.Client);
        (await SpendAsync(member.Client, account, 30m)).EnsureSuccessStatusCode();

        Assert.Equal(HttpStatusCode.Forbidden, (await member.Client.DeleteAsync($"/api/family/members/{owner.Id}")).StatusCode);
        Assert.Equal(HttpStatusCode.Conflict, (await owner.Client.DeleteAsync($"/api/family/members/{owner.Id}")).StatusCode);
        Assert.Equal(HttpStatusCode.NoContent, (await owner.Client.DeleteAsync($"/api/family/members/{member.Id}")).StatusCode);

        Assert.Equal(HttpStatusCode.Unauthorized, (await member.Client.GetAsync("/api/catalogs")).StatusCode);
        Assert.Equal(70m, await api.GetBalanceAsync(account, owner.Client));
        Assert.Equal(1, (await GetAsync(owner.Client, "/api/transactions")).GetArrayLength());
        Assert.Equal(1, (await GetAsync(owner.Client, "/api/family")).GetProperty("members").GetArrayLength());

        var again = await SessionAsync(await LoginAsync(member.Email, Password));
        Assert.Equal(0, (await GetAsync(again.Client, "/api/transactions")).GetArrayLength());
        Assert.True((await GetAsync(again.Client, "/api/family")).GetProperty("isOwner").GetBoolean());
    }

    [Fact]
    public async Task Nobody_can_remove_a_person_from_another_household()
    {
        var owner = await RegisterAsync();
        var stranger = await RegisterAsync();

        Assert.Equal(HttpStatusCode.NotFound, (await owner.Client.DeleteAsync($"/api/family/members/{stranger.Id}")).StatusCode);
        Assert.Equal(HttpStatusCode.NotFound, (await owner.Client.PostAsync($"/api/family/members/{stranger.Id}/recovery-code", null)).StatusCode);
        Assert.Equal(HttpStatusCode.OK, (await stranger.Client.GetAsync("/api/catalogs")).StatusCode);
    }

    [Fact]
    public async Task A_person_can_leave_and_come_back_with_a_new_invitation()
    {
        var owner = await RegisterAsync();
        var member = await RegisterAsync(await InviteAsync(owner));

        var alone = await SessionAsync(await member.Client.DeleteAsync($"/api/family/members/{member.Id}"));
        Assert.Equal(1, (await GetAsync(alone.Client, "/api/family")).GetProperty("members").GetArrayLength());

        var (_, token) = await InviteAsync(owner, member.Email);
        var back = await SessionAsync(await alone.Client.PostAsJsonAsync("/api/family/join", new { invitationToken = token }));
        Assert.Equal(2, (await GetAsync(back.Client, "/api/family")).GetProperty("members").GetArrayLength());
        Assert.Equal(HttpStatusCode.Unauthorized, (await alone.Client.GetAsync("/api/family")).StatusCode);
    }

    [Fact]
    public async Task The_owner_can_hand_the_household_over_and_then_leave()
    {
        var owner = await RegisterAsync();
        var member = await RegisterAsync(await InviteAsync(owner));
        var stranger = await RegisterAsync();
        Task<HttpResponseMessage> HandOverAsync(Person from, Guid to, string password = Password) =>
            from.Client.PutAsJsonAsync("/api/family/owner", new { userId = to, password });

        Assert.Equal(HttpStatusCode.Forbidden, (await HandOverAsync(member, member.Id)).StatusCode);
        Assert.Equal(HttpStatusCode.BadRequest, (await HandOverAsync(owner, member.Id, "wrong")).StatusCode);
        Assert.Equal(HttpStatusCode.NotFound, (await HandOverAsync(owner, stranger.Id)).StatusCode);
        Assert.True((await GetAsync(owner.Client, "/api/family")).GetProperty("isOwner").GetBoolean());

        Assert.Equal(HttpStatusCode.NoContent, (await HandOverAsync(owner, member.Id)).StatusCode);
        Assert.True((await GetAsync(member.Client, "/api/family")).GetProperty("isOwner").GetBoolean());
        Assert.Equal(HttpStatusCode.Forbidden, (await HandOverAsync(owner, owner.Id)).StatusCode);
        Assert.Equal(HttpStatusCode.OK, (await owner.Client.DeleteAsync($"/api/family/members/{owner.Id}")).StatusCode);
        Assert.Equal(1, (await GetAsync(member.Client, "/api/family")).GetProperty("members").GetArrayLength());
    }

    [Fact]
    public async Task Joining_never_discards_a_household_with_data()
    {
        var owner = await RegisterAsync();
        var other = await RegisterAsync();
        // A budget without movements is also work that would be lost.
        (await other.Client.PostAsJsonAsync("/api/catalogs/categories", new { name = "Mascotas", type = 2, monthlyBudget = 30m })).EnsureSuccessStatusCode();
        var (_, token) = await InviteAsync(owner, other.Email);

        Assert.Equal(HttpStatusCode.Conflict, (await other.Client.PostAsJsonAsync("/api/family/join", new { invitationToken = token })).StatusCode);
        Assert.Equal(HttpStatusCode.OK, (await other.Client.GetAsync("/api/catalogs")).StatusCode);
    }

    [Fact]
    public async Task A_recovery_code_changes_the_password_once_and_closes_other_sessions()
    {
        var person = await RegisterAsync();
        Assert.Equal(HttpStatusCode.BadRequest, (await ResetAsync(person.Email, "AAAA-BBBB-CCCC-DDDD")).StatusCode);
        Assert.Equal(HttpStatusCode.BadRequest, (await ResetAsync(CashApiFixture.NewEmail(), person.RecoveryCode!)).StatusCode);

        var reset = await SessionAsync(await ResetAsync(person.Email, person.RecoveryCode!.ToLowerInvariant().Replace("-", " ")));

        Assert.Equal(HttpStatusCode.OK, (await reset.Client.GetAsync("/api/catalogs")).StatusCode);
        Assert.Equal(HttpStatusCode.Unauthorized, (await person.Client.GetAsync("/api/catalogs")).StatusCode);
        Assert.Equal(HttpStatusCode.Unauthorized, (await LoginAsync(person.Email, Password)).StatusCode);
        Assert.Equal(HttpStatusCode.OK, (await LoginAsync(person.Email, "another-password")).StatusCode);
        Assert.Equal(HttpStatusCode.BadRequest, (await ResetAsync(person.Email, person.RecoveryCode)).StatusCode);
        Assert.NotEqual(person.RecoveryCode, reset.RecoveryCode);
    }

    [Fact]
    public async Task Simultaneous_resets_with_one_code_change_the_password_once()
    {
        var person = await RegisterAsync();

        var responses = await Task.WhenAll(Enumerable.Range(0, 6).Select(_ => ResetAsync(person.Email, person.RecoveryCode!)));

        Assert.Equal(1, responses.Count(r => r.StatusCode == HttpStatusCode.OK));
    }

    [Fact]
    public async Task A_new_recovery_code_needs_the_password_or_the_household_owner()
    {
        var owner = await RegisterAsync();
        var member = await RegisterAsync(await InviteAsync(owner));

        Assert.Equal(HttpStatusCode.BadRequest, (await member.Client.PostAsJsonAsync("/api/account/recovery-code", new { password = "wrong" })).StatusCode);
        Assert.Equal(HttpStatusCode.Forbidden, (await member.Client.PostAsync($"/api/family/members/{owner.Id}/recovery-code", null)).StatusCode);
        Assert.Equal(HttpStatusCode.BadRequest, (await owner.Client.PostAsync($"/api/family/members/{owner.Id}/recovery-code", null)).StatusCode);

        var own = await CodeAsync(await member.Client.PostAsJsonAsync("/api/account/recovery-code", new { password = Password }));
        var fromOwner = await CodeAsync(await owner.Client.PostAsync($"/api/family/members/{member.Id}/recovery-code", null));
        Assert.Equal(HttpStatusCode.BadRequest, (await ResetAsync(member.Email, own)).StatusCode);
        Assert.Equal(HttpStatusCode.OK, (await ResetAsync(member.Email, fromOwner)).StatusCode);
    }

    [Fact]
    public async Task A_movement_sent_twice_is_recorded_once()
    {
        var person = await RegisterAsync();
        var source = await api.CreateAccountAsync(100m, person.Client);
        var destination = await api.CreateAccountAsync(0m, person.Client);
        var category = await api.GetCategoryIdAsync(2, person.Client);
        var expense = new { id = Guid.NewGuid(), accountId = source, categoryId = category, amount = 10m, type = 2, description = "Demo" };
        var transfer = new { id = Guid.NewGuid(), sourceAccountId = source, destinationAccountId = destination, amount = 25m, date = "2026-01-05T15:00:00Z" };

        for (var i = 0; i < 2; i++)
        {
            (await person.Client.PostAsJsonAsync("/api/transactions", expense)).EnsureSuccessStatusCode();
            (await person.Client.PostAsJsonAsync("/api/catalogs/accounts/transfer", transfer)).EnsureSuccessStatusCode();
        }

        Assert.Equal(65m, await api.GetBalanceAsync(source, person.Client));
        Assert.Equal(25m, await api.GetBalanceAsync(destination, person.Client));
        var recent = await GetAsync(person.Client, "/api/transactions/recent");
        Assert.Equal(2, recent.GetArrayLength());
        Assert.Contains(recent.EnumerateArray(), t => t.GetProperty("date").GetDateTime() == new DateTime(2026, 1, 5, 15, 0, 0, DateTimeKind.Utc));
    }

    [Fact]
    public async Task Data_from_a_device_arrives_complete_and_only_once()
    {
        var owner = await RegisterAsync();
        var now = DateTime.UtcNow;
        var data = new
        {
            accounts = new[] { new { name = "Banco Demo", type = "Banco", balance = 250.10m, dueDate = "2027-01-15" } },
            categories = new[] { new { name = "Servicios", type = 2, monthlyBudget = 80m, bucket503020 = "Necesidades (50%)" } },
            movements = new object[]
            {
                new { description = "Luz", amount = 40m, type = 2, category = "Servicios", account = "Banco Demo", memberName = "Luis Demo", date = now, billId = "b1" },
                new { description = "Cuota", amount = 33.33m, type = 2, category = "Servicios", account = "Banco Demo", memberName = "Ana Demo", date = now, installmentId = "i1" },
                new { description = "Retiro", amount = 20m, type = 3, category = "Transferencia", account = "Banco Demo", destinationAccount = "Cuenta borrada", memberName = "Ana Demo", date = now }
            },
            bills = new[] { new { id = "b1", name = "Luz", category = "Servicios", amount = 40m, dueDay = 5, everyMonths = 2, dueMonth = 12 } },
            installments = new[] { new { id = "i1", cardName = "Visa", description = "Silla", totalAmount = 100m, totalInstallments = 3, paidInstallments = 1, paidAmount = 33.33m, cutOffDay = 15, dueDay = 2 } },
            goals = new[] { new { title = "Viaje", targetAmount = 500m, currentAmount = 50m, targetDate = now.AddYears(1) } }
        };

        Assert.Equal(HttpStatusCode.NoContent, (await owner.Client.PostAsJsonAsync("/api/import", data)).StatusCode);

        var catalogs = await GetAsync(owner.Client, "/api/catalogs");
        Assert.Equal(["Banco Demo", "Cuenta borrada"], catalogs.GetProperty("accounts").EnumerateArray().Select(a => a.GetProperty("name").GetString()).Order());
        Assert.Contains(catalogs.GetProperty("accounts").EnumerateArray(), a => a.GetProperty("balance").GetDecimal() == 250.10m && a.GetProperty("dueDate").GetString() == "2027-01-15");
        var movements = await GetAsync(owner.Client, "/api/transactions");
        Assert.Equal(3, movements.GetArrayLength());
        var bill = (await GetAsync(owner.Client, "/api/bills"))[0];
        Assert.Equal((true, 2, 12), (bill.GetProperty("isPaidThisMonth").GetBoolean(), bill.GetProperty("everyMonths").GetInt32(), bill.GetProperty("dueMonth").GetInt32()));

        // The links survive: undoing the installment payment makes it pending again.
        var payment = movements.EnumerateArray().Single(m => m.GetProperty("description").GetString() == "Cuota").GetProperty("id").GetGuid();
        (await owner.Client.DeleteAsync($"/api/transactions/{payment}")).EnsureSuccessStatusCode();
        Assert.Equal(0, (await GetAsync(owner.Client, "/api/installments"))[0].GetProperty("paidInstallments").GetInt32());

        Assert.Equal(HttpStatusCode.Conflict, (await owner.Client.PostAsJsonAsync("/api/import", data)).StatusCode);
        Assert.Equal(HttpStatusCode.BadRequest, (await (await RegisterAsync()).Client.PostAsJsonAsync("/api/import", new { })).StatusCode);
    }

    [Fact]
    public async Task A_copy_of_a_household_restores_everything_in_an_empty_one()
    {
        static DateTimeOffset At(int day) => new(2026, 1, day, 15, 30, 0, TimeSpan.Zero);
        string bill = Guid.NewGuid().ToString(), plan = Guid.NewGuid().ToString(), chore = Guid.NewGuid().ToString();
        var copy = new ImportCommand(
            [new("Banco Demo", "Ahorro", 250.10m), new("Ana Demo", "Préstamo", -80.00m, new(2027, 1, 15))],
            [new("Servicios", TransactionType.Expense, 80.00m, "Deseos / Estilo de Vida (30%)"), new("Sueldo", TransactionType.Income, 0.00m, "Necesidades (50%)")],
            [
                new("Luz de enero", 40.00m, TransactionType.Expense, "Servicios", "Banco Demo", null, "Luis Demo", At(9), bill, null),
                new("Cuota", 33.33m, TransactionType.Expense, "Servicios", "Banco Demo", null, "Luis Demo", At(8), null, plan),
                new("Préstamo", 20.00m, TransactionType.Transfer, null, "Banco Demo", "Ana Demo", "Luis Demo", At(7), null, null),
                new("Enero", 500.00m, TransactionType.Income, "Sueldo", "Banco Demo", null, "Luis Demo", At(6), null, null)
            ],
            [new(bill, "Luz", "Servicios", 40.00m, 5, 2, 12)],
            [new(plan, "Visa", "Silla", 100.00m, 3, 1, 33.33m, 15, 2)],
            [new("Viaje", 500.00m, 50.00m, At(30))],
            [
                new("Emma", null,
                    [new(chore, "Leer", 15, ChoreRepeat.Daily, At(1), Days: 31)],
                    [new(chore, "Leer mucho", 20, new(2026, 1, 2), ChoreStatus.Approved, At(2))],
                    [new(20, "Leer mucho", At(2)), new(-10, "Tiempo de uso", At(3))], 60, 480, 1200, new(2026, 1, 3), 10, new(90, 600, 1300)),
                new("Bruno", null, [], [], [new(30, "Premio", At(4))])
            ],
            [new("Arroz", "2 kg", 3.50m, true, At(4), null, "Luis Demo"), new("Leche", "", null, false, At(5), At(6), "Luis Demo")],
            [new("Aceite", PantryLevel.Low), new("Yogur", PantryLevel.Enough, new(2026, 1, 9))],
            [new("Cisterna", UpkeepKind.Maintenance, new(2026, 7, 1), 6, 7, "Techo", new(2026, 1, 1)), new("Pintar", UpkeepKind.Maintenance, null, LastDoneOn: new(2026, 1, 2), Note: ""), new("Pasaporte", UpkeepKind.Expiry, new(2030, 2, 28), 0, 90, "")]);
        var owner = await RegisterAsync();
        (await owner.Client.PostAsJsonAsync("/api/import", copy)).EnsureSuccessStatusCode();
        // Minutes in use do not run while the copy waits in a file.
        var bruno = (await GetAsync(owner.Client, "/api/children"))[1].GetProperty("id").GetGuid();
        (await owner.Client.PostAsync($"/api/children/{bruno}/timer/start", null)).EnsureSuccessStatusCode();

        var member = await RegisterAsync(await InviteAsync(owner));
        var saved = await ExportAsync(member);
        Assert.Equal(WithoutIds(copy), WithoutIds(saved));

        var other = await RegisterAsync();
        Assert.Empty((await ExportAsync(other)).Movements);
        (await other.Client.PostAsJsonAsync("/api/import", saved)).EnsureSuccessStatusCode();
        Assert.Equal(WithoutIds(copy), WithoutIds(await ExportAsync(other)));
    }

    [Fact]
    public async Task A_deleted_account_takes_its_household_with_it_only_when_nobody_else_is_there()
    {
        static Task<HttpResponseMessage> DeleteAsync(Person person, string password) =>
            person.Client.PostAsJsonAsync("/api/account/delete", new { password });
        var owner = await RegisterAsync();
        var member = await RegisterAsync(await InviteAsync(owner));
        var account = await api.CreateAccountAsync(100m, owner.Client);
        (await SpendAsync(member.Client, account, 30m)).EnsureSuccessStatusCode();
        var category = await api.GetCategoryIdAsync(2, owner.Client);
        var bill = await owner.Client.PostAsJsonAsync("/api/bills", new { name = "Luz", categoryId = category, amount = 10m, dueDayOfMonth = 5 });
        bill.EnsureSuccessStatusCode();
        var billId = (await bill.Content.ReadFromJsonAsync<JsonElement>()).GetProperty("id").GetGuid();
        (await owner.Client.PostAsJsonAsync($"/api/bills/{billId}/pay", new { accountId = account })).EnsureSuccessStatusCode();
        (await owner.Client.PostAsJsonAsync("/api/children", new { name = "Emma" })).EnsureSuccessStatusCode();

        Assert.Equal(HttpStatusCode.Conflict, (await DeleteAsync(owner, Password)).StatusCode);
        Assert.Equal(HttpStatusCode.BadRequest, (await DeleteAsync(member, "wrong-password")).StatusCode);
        Assert.Equal(HttpStatusCode.NoContent, (await DeleteAsync(member, Password)).StatusCode);

        Assert.Equal(HttpStatusCode.Unauthorized, (await member.Client.GetAsync("/api/catalogs")).StatusCode);
        Assert.Equal(HttpStatusCode.Unauthorized, (await LoginAsync(member.Email, Password)).StatusCode);
        Assert.Equal(60m, await api.GetBalanceAsync(account, owner.Client));
        Assert.Equal(2, (await GetAsync(owner.Client, "/api/transactions")).GetArrayLength());
        Assert.False(await InDatabaseAsync(db => db.Invitations.IgnoreQueryFilters().AnyAsync(i => i.InvitedEmail == member.Email)));

        var householdId = (await InDatabaseAsync(db => db.Users.SingleAsync(u => u.Id == owner.Id))).HouseholdId;
        Assert.Equal(HttpStatusCode.NoContent, (await DeleteAsync(owner, Password)).StatusCode);
        // Everything else in the household needs it to exist.
        Assert.False(await InDatabaseAsync(db => db.Households.AnyAsync(h => h.Id == householdId)));

        var again = await SessionAsync(await api.Anonymous.PostAsJsonAsync("/api/auth/register", new { fullName = "Demo", email = owner.Email, password = Password }));
        Assert.Equal(0, (await GetAsync(again.Client, "/api/transactions/recent")).GetArrayLength());
    }

    private async Task<T> InDatabaseAsync<T>(Func<CashDbContext, Task<T>> read)
    {
        await using var scope = api.Services.CreateAsyncScope();
        return await read(scope.ServiceProvider.GetRequiredService<CashDbContext>());
    }

    private static async Task<ImportCommand> ExportAsync(Person person) => (await person.Client.GetFromJsonAsync<ImportCommand>("/api/export"))!;

    /// <summary>The ids only link the parts of a copy, so each one becomes its place in the text.</summary>
    private static string WithoutIds(ImportCommand copy)
    {
        var ids = new List<string>();
        return Regex.Replace(JsonSerializer.Serialize(copy), "[0-9a-f-]{36}", id =>
        {
            if (!ids.Contains(id.Value)) ids.Add(id.Value);
            return $"id {ids.IndexOf(id.Value)}";
        });
    }

    private sealed record Person(HttpClient Client, Guid Id, string Email, string? RecoveryCode);

    private async Task<Person> RegisterAsync((string Email, string Token)? invitation = null)
    {
        var response = await api.Anonymous.PostAsJsonAsync("/api/auth/register", new
        {
            fullName = "Demo", email = invitation?.Email ?? CashApiFixture.NewEmail(), password = Password, invitationToken = invitation?.Token
        });
        return await SessionAsync(response);
    }

    private async Task<Person> SessionAsync(HttpResponseMessage response)
    {
        response.EnsureSuccessStatusCode();
        var json = await response.Content.ReadFromJsonAsync<JsonElement>();
        return new(api.ClientFor(json.GetProperty("token").GetString()!), json.GetProperty("userId").GetGuid(), json.GetProperty("email").GetString()!, json.GetProperty("recoveryCode").GetString());
    }

    private static async Task<(string Email, string Token)> InviteAsync(Person owner, string? email = null)
    {
        email ??= CashApiFixture.NewEmail();
        var response = await owner.Client.PostAsJsonAsync("/api/family/invitations", new { invitedName = "Member Demo", invitedEmail = email });
        response.EnsureSuccessStatusCode();
        return (email, (await response.Content.ReadFromJsonAsync<JsonElement>()).GetProperty("invitationToken").GetString()!);
    }

    private async Task<HttpResponseMessage> SpendAsync(HttpClient client, Guid account, decimal amount) =>
        await client.PostAsJsonAsync("/api/transactions", new { accountId = account, categoryId = await api.GetCategoryIdAsync(2, client), amount, type = 2, description = "Demo" });

    private Task<HttpResponseMessage> LoginAsync(string email, string password) => api.Anonymous.PostAsJsonAsync("/api/auth/login", new { email, password });

    private Task<HttpResponseMessage> ResetAsync(string email, string recoveryCode) =>
        api.Anonymous.PostAsJsonAsync("/api/auth/reset-password", new { email, recoveryCode, newPassword = "another-password" });

    private static Task<JsonElement> GetAsync(HttpClient client, string url) => client.GetFromJsonAsync<JsonElement>(url);

    private static async Task<string> CodeAsync(HttpResponseMessage response)
    {
        response.EnsureSuccessStatusCode();
        return (await response.Content.ReadFromJsonAsync<JsonElement>()).GetProperty("recoveryCode").GetString()!;
    }
}
