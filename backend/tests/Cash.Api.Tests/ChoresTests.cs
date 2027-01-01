using System.Net;
using System.Net.Http.Json;
using System.Text.Json;
using Cash.Infrastructure.Persistence;
using Microsoft.EntityFrameworkCore;
using Microsoft.Extensions.DependencyInjection;

namespace Cash.Api.Tests;

/// <summary>Chores that earn screen time, and the limited access of a child's device.</summary>
[Collection(CashApiCollection.Name)]
public sealed class ChoresTests(CashApiFixture api)
{
    [Fact]
    public async Task A_chore_gives_its_minutes_once_an_adult_approves_it()
    {
        var parent = await api.RegisterAsync("Demo");
        var id = await AddChildAsync(parent, "Emma");
        var chore = await AddChoreAsync(parent, id, 30, repeat: 1);
        var device = await LinkAsync(parent, id);

        await OkAsync(device.PostAsync($"/api/child/chores/{chore}/done", null));
        Assert.Equal(HttpStatusCode.Conflict, (await device.PostAsync($"/api/child/chores/{chore}/done", null)).StatusCode);
        var waiting = await ChildAsync(parent, id);
        Assert.Equal((0, 0), (waiting.GetProperty("balanceMinutes").GetInt32(), Status(waiting)));

        var request = waiting.GetProperty("requests")[0].GetProperty("id").GetGuid();
        var answers = await Task.WhenAll(Enumerable.Range(0, 5).Select(_ => parent.PostAsync($"/api/chore-requests/{request}/approve", null)));

        Assert.Equal(1, answers.Count(a => a.IsSuccessStatusCode));
        var approved = await device.GetFromJsonAsync<JsonElement>("/api/child");
        Assert.Equal((30, 1), (approved.GetProperty("balanceMinutes").GetInt32(), Status(approved)));
        Assert.Equal(1, approved.GetProperty("history").GetArrayLength());
    }

    [Fact]
    public async Task A_rejected_chore_can_be_done_again_and_an_adult_can_mark_it_directly()
    {
        var parent = await api.RegisterAsync("Demo");
        var id = await AddChildAsync(parent, "Emma");
        var chore = await AddChoreAsync(parent, id, 20);
        var device = await LinkAsync(parent, id);

        await OkAsync(device.PostAsync($"/api/child/chores/{chore}/done", null));
        var request = (await ChildAsync(parent, id)).GetProperty("requests")[0].GetProperty("id").GetGuid();
        await OkAsync(parent.PostAsync($"/api/chore-requests/{request}/reject", null));
        Assert.Equal(HttpStatusCode.Conflict, (await parent.PostAsync($"/api/chore-requests/{request}/approve", null)).StatusCode);
        Assert.Equal(2, Status(await ChildAsync(parent, id)));

        await OkAsync(parent.PostAsync($"/api/chores/{chore}/done", null));
        var child = await ChildAsync(parent, id);
        Assert.Equal((20, 1), (child.GetProperty("balanceMinutes").GetInt32(), Status(child)));
    }

    [Fact]
    public async Task Using_screen_time_spends_minutes_and_never_goes_below_zero()
    {
        var parent = await api.RegisterAsync("Demo");
        var id = await AddChildAsync(parent, "Emma");
        var device = await LinkAsync(parent, id);
        Assert.Equal(HttpStatusCode.Conflict, (await device.PostAsync("/api/child/timer/start", null)).StatusCode);
        await OkAsync(parent.PostAsJsonAsync($"/api/children/{id}/minutes", new { minutes = 30 }));
        Assert.Equal(HttpStatusCode.Conflict, (await parent.PostAsJsonAsync($"/api/children/{id}/minutes", new { minutes = -31 })).StatusCode);

        await OkAsync(device.PostAsync("/api/child/timer/start", null));
        await OkAsync(device.PostAsync("/api/child/timer/start", null));
        Assert.InRange((await ChildAsync(parent, id)).GetProperty("secondsLeft").GetInt32(), 1700, 1800);
        await RewindTimerAsync(id, TimeSpan.FromSeconds(610));
        await OkAsync(device.PostAsync("/api/child/timer/stop", null));
        Assert.Equal(19, (await ChildAsync(parent, id)).GetProperty("balanceMinutes").GetInt32());

        // Runs out while nobody is looking. Minutes given afterwards are not consumed.
        await OkAsync(device.PostAsync("/api/child/timer/start", null));
        await RewindTimerAsync(id, TimeSpan.FromHours(3));
        await OkAsync(parent.PostAsJsonAsync($"/api/children/{id}/minutes", new { minutes = 5, reason = "Premio" }));
        var child = await ChildAsync(parent, id);
        Assert.Equal(5, child.GetProperty("balanceMinutes").GetInt32());
        Assert.Equal(JsonValueKind.Null, child.GetProperty("secondsLeft").ValueKind);
        Assert.Equal(5, child.GetProperty("history").EnumerateArray().Sum(h => h.GetProperty("minutes").GetInt32()));
    }

    [Fact]
    public async Task A_daily_limit_and_allowed_hours_stop_the_timer_and_keep_the_other_minutes()
    {
        var parent = await api.RegisterAsync("Demo");
        var id = await AddChildAsync(parent, "Emma");
        var device = await LinkAsync(parent, id);
        await OkAsync(parent.PostAsJsonAsync($"/api/children/{id}/minutes", new { minutes = 100 }));
        Task<HttpResponseMessage> Limit(object limits) => parent.PutAsJsonAsync($"/api/children/{id}/limits", limits);

        Assert.Equal(HttpStatusCode.BadRequest, (await Limit(new { dailyLimitMinutes = 0 })).StatusCode);
        Assert.Equal(HttpStatusCode.BadRequest, (await Limit(new { allowedFromMinute = 600 })).StatusCode);
        Assert.Equal(HttpStatusCode.BadRequest, (await Limit(new { allowedFromMinute = 600, allowedToMinute = 600 })).StatusCode);
        Assert.Equal(HttpStatusCode.Forbidden, (await device.PutAsJsonAsync($"/api/children/{id}/limits", new { })).StatusCode);

        // Ten minutes from now to the end of the day, or the day before when that is not possible, are never allowed.
        var minute = (int)HouseholdNow.TimeOfDay.TotalMinutes;
        await OkAsync(Limit(minute < 720 ? new { allowedFromMinute = minute + 10, allowedToMinute = 1440 } : new { allowedFromMinute = 0, allowedToMinute = minute - 10 }));
        Assert.Equal(HttpStatusCode.Conflict, (await device.PostAsync("/api/child/timer/start", null)).StatusCode);

        await OkAsync(Limit(new { dailyLimitMinutes = 30, allowedFromMinute = 0, allowedToMinute = 1440 }));
        await OkAsync(device.PostAsync("/api/child/timer/start", null));
        Assert.InRange((await ChildAsync(parent, id)).GetProperty("secondsLeft").GetInt32(), 0, 1800);
        // A lower limit also stops minutes that are being used, and what was used still counts.
        await RewindTimerAsync(id, TimeSpan.FromSeconds(290));
        await OkAsync(Limit(new { dailyLimitMinutes = 1 }));
        Assert.Equal(95, (await ChildAsync(parent, id)).GetProperty("balanceMinutes").GetInt32());
        Assert.Equal(HttpStatusCode.Conflict, (await device.PostAsync("/api/child/timer/start", null)).StatusCode);

        // Five of the ten minutes are left today. The others stay for another day.
        await OkAsync(Limit(new { dailyLimitMinutes = 10 }));
        await OkAsync(device.PostAsync("/api/child/timer/start", null));
        await RewindTimerAsync(id, TimeSpan.FromMinutes(6));
        var child = await ChildAsync(parent, id);
        Assert.Equal((90, 10), (child.GetProperty("balanceMinutes").GetInt32(), child.GetProperty("usedTodayMinutes").GetInt32()));
        Assert.Equal(JsonValueKind.Null, child.GetProperty("secondsLeft").ValueKind);
        Assert.Equal(HttpStatusCode.Conflict, (await device.PostAsync("/api/child/timer/start", null)).StatusCode);

        await OkAsync(Limit(new { }));
        await OkAsync(device.PostAsync("/api/child/timer/start", null));

        // New hours that leave out the start of the timer but allow the present do not stop it.
        await RewindTimerAsync(id, TimeSpan.FromSeconds(590));
        await OkAsync(Limit(new { allowedFromMinute = Math.Max(0, minute - 2), allowedToMinute = 1440 }));
        child = await ChildAsync(parent, id);
        // Just after midnight there is no earlier time to leave out, so the timer goes on unchanged.
        Assert.Equal(minute < 13 ? 90 : 80, child.GetProperty("balanceMinutes").GetInt32());
        Assert.Equal(JsonValueKind.Number, child.GetProperty("secondsLeft").ValueKind);
        Assert.Equal(-300, child.GetProperty("utcOffsetMinutes").GetInt32());
    }

    [Fact]
    public async Task A_daily_chore_is_only_done_on_its_days()
    {
        var parent = await api.RegisterAsync("Demo");
        var id = await AddChildAsync(parent, "Emma");
        var device = await LinkAsync(parent, id);
        var chore = await AddChoreAsync(parent, id, 20, repeat: 1);
        var saved = (await ChildAsync(parent, id)).GetProperty("chores")[0];
        Assert.Equal((127, true), (saved.GetProperty("days").GetInt32(), saved.GetProperty("isDueToday").GetBoolean()));
        Task<HttpResponseMessage> Edit(int days, int repeat = 1) => parent.PutAsJsonAsync($"/api/chores/{chore}", new { title = "Ordenar", minutes = 20, repeat, days });

        Assert.Equal(HttpStatusCode.BadRequest, (await Edit(0)).StatusCode);
        Assert.Equal(HttpStatusCode.BadRequest, (await Edit(128)).StatusCode);
        var today = 1 << ((int)HouseholdNow.DayOfWeek + 6) % 7;
        await OkAsync(Edit(127 - today));
        Assert.False((await ChildAsync(parent, id)).GetProperty("chores")[0].GetProperty("isDueToday").GetBoolean());
        Assert.Equal(HttpStatusCode.Conflict, (await device.PostAsync($"/api/child/chores/{chore}/done", null)).StatusCode);
        Assert.Equal(HttpStatusCode.Conflict, (await parent.PostAsync($"/api/chores/{chore}/done", null)).StatusCode);

        await OkAsync(Edit(today));
        await OkAsync(device.PostAsync($"/api/child/chores/{chore}/done", null));
        // Days are only for daily chores.
        await OkAsync(Edit(1, repeat: 2));
        Assert.Equal(127, (await ChildAsync(parent, id)).GetProperty("chores")[0].GetProperty("days").GetInt32());
    }

    [Fact]
    public async Task The_weekend_can_have_other_limits()
    {
        var parent = await api.RegisterAsync("Demo");
        // The tenth of January of 2026 is a Saturday.
        HttpClient At(int day, int hour, int minute) => api.ClientAt(parent, new DateTimeOffset(2026, 1, day, hour, minute, 0, TimeSpan.FromHours(-5)));
        async Task<(Guid Id, int SecondsLeft)> StartAsync(HttpClient client, object limits)
        {
            var id = await AddChildAsync(client, $"Emma {Guid.NewGuid():N}"[..20]);
            await OkAsync(client.PostAsJsonAsync($"/api/children/{id}/minutes", new { minutes = 100 }));
            await OkAsync(client.PutAsJsonAsync($"/api/children/{id}/limits", limits));
            await OkAsync(client.PostAsync($"/api/children/{id}/timer/start", null));
            return (id, (await ChildAsync(client, id)).GetProperty("secondsLeft").GetInt32());
        }

        var minutes = new { dailyLimitMinutes = 20, weekend = new { dailyLimitMinutes = 10 } };
        var saturday = At(10, 12, 0);
        var (emma, left) = await StartAsync(saturday, minutes);
        Assert.Equal(600, left);
        Assert.Equal(10, (await ChildAsync(saturday, emma)).GetProperty("weekend").GetProperty("dailyLimitMinutes").GetInt32());
        Assert.Equal(HttpStatusCode.BadRequest, (await saturday.PutAsJsonAsync($"/api/children/{emma}/limits", new { weekend = new { dailyLimitMinutes = 0 } })).StatusCode);
        await OkAsync(saturday.PutAsJsonAsync($"/api/children/{emma}/limits", new { dailyLimitMinutes = 30 }));
        var child = await ChildAsync(saturday, emma);
        Assert.Equal((1800, JsonValueKind.Null), (child.GetProperty("secondsLeft").GetInt32(), child.GetProperty("weekend").ValueKind));

        Assert.Equal(1200, (await StartAsync(At(12, 12, 0), minutes)).SecondsLeft);

        // Sunday night does not go on into Monday, which has other limits. Saturday does go on into Sunday.
        var hours = new { allowedFromMinute = 900, allowedToMinute = 1200, weekend = new { } };
        Assert.Equal(600, (await StartAsync(At(11, 23, 50), hours)).SecondsLeft);
        Assert.Equal(6000, (await StartAsync(At(10, 23, 50), hours)).SecondsLeft);
        Assert.Equal(6000, (await StartAsync(At(11, 23, 50), new { dailyLimitMinutes = 100 })).SecondsLeft);
    }

    [Fact]
    public async Task The_weeks_of_a_child_add_up_chores_and_minutes()
    {
        var parent = await api.RegisterAsync("Demo");
        var id = await AddChildAsync(parent, "Emma");
        var chore = await AddChoreAsync(parent, id, 30);
        await OkAsync(parent.PostAsync($"/api/chores/{chore}/done", null));
        await OkAsync(parent.PostAsJsonAsync($"/api/children/{id}/minutes", new { minutes = 15 }));
        await OkAsync(parent.PostAsJsonAsync($"/api/children/{id}/minutes", new { minutes = -5 }));
        await InDatabaseAsync(db => db.ScreenTime.IgnoreQueryFilters().Where(e => e.ChildId == id && e.Minutes == 15)
            .ExecuteUpdateAsync(s => s.SetProperty(e => e.Date, e => e.Date.AddDays(-7))));
        // This timer ran out, and nobody has looked since.
        await OkAsync(parent.PostAsync($"/api/children/{id}/timer/start", null));
        await RewindTimerAsync(id, TimeSpan.FromMinutes(40));

        var weeks = await parent.GetFromJsonAsync<JsonElement>($"/api/children/{id}/weeks");

        int Sum(string field, params int[] of) => of.Sum(w => weeks[w].GetProperty("days").EnumerateArray().Sum(d => d.GetProperty(field).GetInt32()));
        Assert.Equal(4, weeks.GetArrayLength());
        Assert.Equal((1, 30, 5), (Sum("choresDone", 0), Sum("earnedMinutes", 0), Sum("removedMinutes", 0)));
        Assert.Equal(15, Sum("earnedMinutes", 1));
        // Forty minutes ago can be last week, just after midnight on a Monday.
        Assert.Equal(40, Sum("usedMinutes", 0, 1));

        await OkAsync(parent.PostAsJsonAsync($"/api/children/{id}/minutes", new { minutes = 60 }));
        await OkAsync(parent.PostAsync($"/api/children/{id}/timer/start", null));
        await RewindTimerAsync(id, TimeSpan.FromSeconds(1190));
        weeks = await parent.GetFromJsonAsync<JsonElement>($"/api/children/{id}/weeks");
        Assert.Equal(60, Sum("usedMinutes", 0, 1));
        Assert.Equal(JsonValueKind.Number, (await ChildAsync(parent, id)).GetProperty("secondsLeft").ValueKind);
        var stranger = await api.RegisterAsync("Other");
        Assert.Equal(HttpStatusCode.NotFound, (await stranger.GetAsync($"/api/children/{id}/weeks")).StatusCode);
    }

    [Fact]
    public async Task A_childs_device_only_reaches_its_own_chores()
    {
        var parent = await api.RegisterAsync("Demo");
        var emma = await AddChildAsync(parent, "Emma");
        var leo = await AddChildAsync(parent, "Leo");
        var leosChore = await AddChoreAsync(parent, leo, 10);
        var device = await LinkAsync(parent, emma);

        foreach (var path in new[] { "dashboard", "catalogs", "transactions", "transactions/recent", "bills", "installments", "goals", "family", "children", "pantry", "reports/export-csv", "export" })
            Assert.Equal(HttpStatusCode.Forbidden, (await device.GetAsync($"/api/{path}")).StatusCode);
        Assert.Equal(HttpStatusCode.Forbidden, (await device.PostAsJsonAsync($"/api/children/{emma}/minutes", new { minutes = 60 })).StatusCode);
        Assert.Equal(HttpStatusCode.Forbidden, (await device.PostAsync($"/api/chores/{leosChore}/done", null)).StatusCode);
        Assert.Equal(HttpStatusCode.NotFound, (await device.PostAsync($"/api/child/chores/{leosChore}/done", null)).StatusCode);
        Assert.Equal(HttpStatusCode.Forbidden, (await parent.GetAsync("/api/child")).StatusCode);

        // Another household sees and changes nothing.
        var stranger = await api.RegisterAsync("Stranger");
        Assert.Equal(0, (await stranger.GetFromJsonAsync<JsonElement>("/api/children")).GetArrayLength());
        Assert.Equal(HttpStatusCode.NotFound, (await stranger.PostAsJsonAsync($"/api/children/{emma}/minutes", new { minutes = 60 })).StatusCode);
        Assert.Equal(HttpStatusCode.NotFound, (await stranger.PostAsync($"/api/children/{emma}/link-code", null)).StatusCode);
        Assert.Equal(HttpStatusCode.NotFound, (await stranger.PostAsync($"/api/chores/{leosChore}/done", null)).StatusCode);
        Assert.Equal(HttpStatusCode.NotFound, (await stranger.PostAsJsonAsync("/api/chores", new { childIds = new[] { emma }, title = "X", minutes = 5 })).StatusCode);
    }

    [Fact]
    public async Task A_link_code_works_once_and_an_adult_can_close_the_device()
    {
        var parent = await api.RegisterAsync("Demo");
        var id = await AddChildAsync(parent, "Emma");
        var code = await CodeAsync(parent, id);
        var attempts = await Task.WhenAll(Enumerable.Range(0, 5).Select(_ => api.Anonymous.PostAsJsonAsync("/api/auth/child", new { code })));
        var session = Assert.Single(attempts, a => a.IsSuccessStatusCode);
        var device = api.ClientFor((await session.Content.ReadFromJsonAsync<JsonElement>()).GetProperty("token").GetString()!);
        await OkAsync(device.GetAsync("/api/child"));

        var unused = await CodeAsync(parent, id);
        await OkAsync(parent.DeleteAsync($"/api/children/{id}/devices"));
        Assert.Equal(HttpStatusCode.Unauthorized, (await device.GetAsync("/api/child")).StatusCode);
        Assert.Equal(HttpStatusCode.BadRequest, (await api.Anonymous.PostAsJsonAsync("/api/auth/child", new { code = unused })).StatusCode);

        var expired = await CodeAsync(parent, id);
        await InDatabaseAsync(db => db.Children.IgnoreQueryFilters().Where(c => c.Id == id)
            .ExecuteUpdateAsync(s => s.SetProperty(c => c.LinkCodeExpiresAt, DateTime.UtcNow.AddSeconds(-1))));
        Assert.Equal(HttpStatusCode.BadRequest, (await api.Anonymous.PostAsJsonAsync("/api/auth/child", new { code = expired })).StatusCode);

        var last = await LinkAsync(parent, id);
        await OkAsync(parent.DeleteAsync($"/api/children/{id}"));
        Assert.Equal(HttpStatusCode.Unauthorized, (await last.GetAsync("/api/child")).StatusCode);
    }

    [Fact]
    public async Task Chores_from_a_device_arrive_with_their_minutes()
    {
        var parent = await api.RegisterAsync("Demo");
        var now = DateTime.UtcNow;
        object Data(int used) => new
        {
            accounts = Array.Empty<object>(), categories = Array.Empty<object>(), movements = Array.Empty<object>(), bills = Array.Empty<object>(), installments = Array.Empty<object>(), goals = Array.Empty<object>(),
            children = new[]
            {
                new
                {
                    name = "Emma", dailyLimitMinutes = 60, weekend = new { dailyLimitMinutes = 90 },
                    chores = new[] { new { id = "c1", title = "Leer", minutes = 15, repeat = 0, createdAt = now } },
                    completions = new[] { new { choreId = "c1", title = "Leer", minutes = 15, period = "2000-01-01", status = 0, createdAt = now } },
                    history = new[] { new { minutes = 40, description = "Premio", date = now }, new { minutes = -used, description = "Tiempo de uso", date = now } }
                }
            }
        };
        Assert.Equal(HttpStatusCode.BadRequest, (await parent.PostAsJsonAsync("/api/import", Data(used: 50))).StatusCode);

        await OkAsync(parent.PostAsJsonAsync("/api/import", Data(used: 10)));

        var child = (await parent.GetFromJsonAsync<JsonElement>("/api/children"))[0];
        Assert.Equal((30, 0), (child.GetProperty("balanceMinutes").GetInt32(), Status(child)));
        Assert.Equal(1, child.GetProperty("requests").GetArrayLength());
        Assert.Equal((60, 90), (child.GetProperty("dailyLimitMinutes").GetInt32(), child.GetProperty("weekend").GetProperty("dailyLimitMinutes").GetInt32()));
        Assert.Equal(127, child.GetProperty("chores")[0].GetProperty("days").GetInt32());
        Assert.Equal(HttpStatusCode.Conflict, (await parent.PostAsJsonAsync("/api/import", Data(used: 10))).StatusCode);
    }

    private static DateTimeOffset HouseholdNow => TimeZoneInfo.ConvertTimeBySystemTimeZoneId(DateTimeOffset.UtcNow, "America/Guayaquil");

    private static int? Status(JsonElement child) =>
        child.GetProperty("chores")[0].GetProperty("status") is { ValueKind: JsonValueKind.Number } status ? status.GetInt32() : null;

    private static async Task<HttpResponseMessage> OkAsync(Task<HttpResponseMessage> request) => (await request).EnsureSuccessStatusCode();

    private static async Task<Guid> AddChildAsync(HttpClient parent, string name) =>
        (await (await OkAsync(parent.PostAsJsonAsync("/api/children", new { name }))).Content.ReadFromJsonAsync<JsonElement>()).GetProperty("id").GetGuid();

    private static async Task<JsonElement> ChildAsync(HttpClient parent, Guid id) =>
        (await parent.GetFromJsonAsync<JsonElement>("/api/children")).EnumerateArray().Single(c => c.GetProperty("id").GetGuid() == id);

    private static async Task<Guid> AddChoreAsync(HttpClient parent, Guid childId, int minutes, int repeat = 0)
    {
        await OkAsync(parent.PostAsJsonAsync("/api/chores", new { childIds = new[] { childId }, title = "Ordenar", minutes, repeat }));
        return (await ChildAsync(parent, childId)).GetProperty("chores")[0].GetProperty("id").GetGuid();
    }

    private static async Task<string> CodeAsync(HttpClient parent, Guid childId) =>
        (await (await OkAsync(parent.PostAsync($"/api/children/{childId}/link-code", null))).Content.ReadFromJsonAsync<JsonElement>()).GetProperty("code").GetString()!;

    private async Task<HttpClient> LinkAsync(HttpClient parent, Guid childId)
    {
        var response = await OkAsync(api.Anonymous.PostAsJsonAsync("/api/auth/child", new { code = (await CodeAsync(parent, childId)).ToLowerInvariant() }));
        return api.ClientFor((await response.Content.ReadFromJsonAsync<JsonElement>()).GetProperty("token").GetString()!);
    }

    private Task RewindTimerAsync(Guid childId, TimeSpan time) => InDatabaseAsync(db => db.Children.IgnoreQueryFilters().Where(c => c.Id == childId)
        .ExecuteUpdateAsync(s => s.SetProperty(c => c.TimerStartedAt, c => c.TimerStartedAt - time)));

    private async Task InDatabaseAsync(Func<CashDbContext, Task> change)
    {
        await using var scope = api.Services.CreateAsyncScope();
        await change(scope.ServiceProvider.GetRequiredService<CashDbContext>());
    }
}
