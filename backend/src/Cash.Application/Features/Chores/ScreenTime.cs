using Cash.Domain;
using Cash.Domain.Entities;
using Cash.Domain.Interfaces;

namespace Cash.Application.Features.Chores;

/// <summary>
/// Changes a child's minutes. Every method locks the child first, so approvals, the timer and corrections that arrive
/// at the same time never count twice.
/// </summary>
public class ScreenTime(IUnitOfWork unitOfWork, HouseholdCalendar calendar, TimeProvider clock)
{
    public const int MaxChoreMinutes = 600;
    public const int MaxAdjustmentMinutes = 1440;
    private const int MinutesPerDay = 1440;
    private const int Weeks = 4;
    private const string UsedDescription = "Tiempo de uso";
    private static readonly DateOnly OnlyPeriod = new(2000, 1, 1);

    private DateTime Now => clock.GetUtcNow().UtcDateTime;

    /// <summary>The period that a chore done now counts for. Weeks start on Monday.</summary>
    public DateOnly PeriodOf(ChoreRepeat repeat)
    {
        var today = DateOnly.FromDateTime(calendar.Today);
        return repeat switch
        {
            ChoreRepeat.Daily => today,
            ChoreRepeat.Weekly => today.AddDays(-(((int)today.DayOfWeek + 6) % 7)),
            _ => OnlyPeriod
        };
    }

    /// <summary>Asks for the minutes of a chore. An adult gives them at once; a child waits for approval.</summary>
    public Task CompleteAsync(Guid choreId, Guid? byChildId, CancellationToken ct) => ChangeAsync(async () =>
    {
        var chore = await unitOfWork.Chores.GetByIdAsync(choreId, ct);
        if (chore is null || (byChildId is not null && chore.ChildId != byChildId)) throw new KeyNotFoundException("La tarea ya no existe.");
        var child = await LockAsync(chore.ChildId, ct);

        if (!IsDueToday(chore)) throw new ConflictException("Esta tarea no toca hoy.");
        var period = PeriodOf(chore.Repeat);
        if (await unitOfWork.ChoreCompletions.AnyAsync(c => c.ChoreId == chore.Id && c.Period == period && c.Status != ChoreStatus.Rejected, ct))
            throw new ConflictException("Esta tarea ya está marcada como hecha.");
        var completion = new ChoreCompletion
        {
            ChildId = child.Id, ChoreId = chore.Id, Title = chore.Title, Minutes = chore.Minutes, Period = period, CreatedAt = Now,
            Status = byChildId is null ? ChoreStatus.Approved : ChoreStatus.Pending
        };
        await unitOfWork.ChoreCompletions.AddAsync(completion, ct);
        if (completion.Status == ChoreStatus.Approved) await RecordAsync(child, completion.Minutes, completion.Title, Now, ct);
    }, ct);

    public Task ReviewAsync(Guid completionId, bool approve, CancellationToken ct) => ChangeAsync(async () =>
    {
        var childId = (await unitOfWork.ChoreCompletions.FindAsync(c => c.Id == completionId, ct)).FirstOrDefault()?.ChildId
            ?? throw new KeyNotFoundException("Esa tarea ya no está por revisar.");
        var child = await LockAsync(childId, ct);
        // Read again after the lock: someone else may have reviewed it meanwhile.
        var completion = await unitOfWork.ChoreCompletions.GetByIdAsync(completionId, ct);
        if (completion is not { Status: ChoreStatus.Pending }) throw new ConflictException("Otra persona ya revisó esta tarea.");

        completion.Status = approve ? ChoreStatus.Approved : ChoreStatus.Rejected;
        if (approve) await RecordAsync(child, completion.Minutes, completion.Title, Now, ct);
    }, ct);

    public Task AdjustAsync(Guid childId, int minutes, string? reason, CancellationToken ct) => ChangeAsync(async () =>
    {
        if (minutes == 0 || Math.Abs(minutes) > MaxAdjustmentMinutes)
            throw new InvalidRequestException($"Los minutos deben estar entre 1 y {MaxAdjustmentMinutes}.");
        var child = await LockAsync(childId, ct);
        if (child.BalanceMinutes - UsedMinutes(child) + minutes < 0) throw new ConflictException("No tiene tantos minutos disponibles.");
        var description = string.IsNullOrWhiteSpace(reason) ? (minutes > 0 ? "Minutos extra" : "Minutos descontados") : reason.Trim();
        await RecordAsync(child, minutes, description, Now, ct);
    }, ct);

    public Task StartAsync(Guid childId, CancellationToken ct) => ChangeAsync(async () =>
    {
        var child = await LockAsync(childId, ct);
        if (child.TimerStartedAt is not null) return;
        if (child.BalanceMinutes <= 0) throw new ConflictException("No quedan minutos disponibles.");
        var now = Now;
        var limits = LimitsOn(child, now);
        if (EndFrom(child, now) <= now)
            throw new ConflictException(UsedToday(child, now) >= limits.DailyLimitMinutes
                ? $"El límite de hoy es de {limits.DailyLimitMinutes} minutos y ya se usó."
                : $"El horario para usar el tiempo es de {HourLabel(limits.AllowedFromMinute)} a {HourLabel(limits.AllowedToMinute)}.");
        child.TimerStartedAt = now;
    }, ct);

    /// <summary>Limits also apply to minutes that are being used now.</summary>
    public Task SetLimitsAsync(Guid childId, DayLimits limits, DayLimits? weekend, CancellationToken ct) => ChangeAsync(async () =>
    {
        var child = await LockAsync(childId, ct);
        var used = UsedMinutes(child);
        SetLimits(child, limits, weekend);
        if (!HasRunOut(child)) return;
        var now = Now;
        await CloseTimerAsync(child, used, now, ct);
        // The new hours may leave out the start of the timer but allow the present.
        if (EndFrom(child, now) > now) child.TimerStartedAt = now;
    }, ct);

    /// <summary>Without weekend limits, the same limits apply every day.</summary>
    public static void SetLimits(Child child, DayLimits limits, DayLimits? weekend)
    {
        Check(limits);
        if (weekend is not null) Check(weekend);
        (child.DailyLimitMinutes, child.AllowedFromMinute, child.AllowedToMinute) = (limits.DailyLimitMinutes, limits.AllowedFromMinute, limits.AllowedToMinute);
        child.HasWeekendLimits = weekend is not null;
        (child.WeekendDailyLimitMinutes, child.WeekendAllowedFromMinute, child.WeekendAllowedToMinute) =
            (weekend?.DailyLimitMinutes, weekend?.AllowedFromMinute, weekend?.AllowedToMinute);
    }

    private static void Check(DayLimits limits)
    {
        var (dailyMinutes, fromMinute, toMinute) = limits;
        if (dailyMinutes is < 1 or > MinutesPerDay) throw new InvalidRequestException($"El límite por día debe estar entre 1 y {MinutesPerDay} minutos.");
        if (fromMinute is null != toMinute is null || fromMinute is < 0 || toMinute > MinutesPerDay || fromMinute >= toMinute)
            throw new InvalidRequestException("El horario debe terminar después de empezar, el mismo día.");
    }

    public Task StopAsync(Guid childId, CancellationToken ct) => ChangeAsync(async () =>
    {
        var child = await LockAsync(childId, ct);
        if (child.TimerStartedAt is null) return;
        await CloseTimerAsync(child, UsedMinutes(child), Now, ct);
    }, ct);

    /// <summary>Everything the app shows about one child, or about all of them.</summary>
    public async Task<IReadOnlyList<ChildDto>> GetAsync(Guid? childId, CancellationToken ct)
    {
        var children = await unitOfWork.Children.FindAsync(c => childId == null || c.Id == childId, ct);
        if (children.Any(HasRunOut))
        {
            foreach (var child in children.Where(HasRunOut)) await ChangeAsync(() => LockAsync(child.Id, ct), ct);
            children = await unitOfWork.Children.FindAsync(c => childId == null || c.Id == childId, ct);
        }

        var (day, week) = (PeriodOf(ChoreRepeat.Daily), PeriodOf(ChoreRepeat.Weekly));
        var historyStart = Now.AddDays(-30);
        var now = Now;
        var utcOffset = (int)(calendar.ToLocal(now) - now).TotalMinutes;
        var chores = (await unitOfWork.Chores.FindAsync(c => childId == null || c.ChildId == childId, ct)).ToLookup(c => c.ChildId);
        var completions = await unitOfWork.ChoreCompletions.FindAsync(c => (childId == null || c.ChildId == childId)
            && (c.Status == ChoreStatus.Pending || c.Period == day || c.Period == week || c.Period == OnlyPeriod), ct);
        var entries = (await unitOfWork.ScreenTime.FindAsync(e => (childId == null || e.ChildId == childId) && e.Date >= historyStart, ct)).ToLookup(e => e.ChildId);

        return children.OrderBy(c => c.CreatedAt).Select(child => new ChildDto(
            child.Id, child.Name, child.BalanceMinutes,
            EndsAt(child) is { } end ? Math.Max(0, (int)(end - Now).TotalSeconds) : null,
            child.TimerStartedAt is { } start ? Math.Max(0, (int)(Now - start).TotalSeconds) : null,
            child.DailyLimitMinutes, child.AllowedFromMinute, child.AllowedToMinute, child.HasWeekendLimits ? WeekendLimits(child) : null, UsedToday(child, Now), utcOffset,
            child.HasLinkedDevice,
            chores[child.Id].OrderBy(c => c.CreatedAt).Select(c => (Chore: c, Last: LastOf(c, completions))).Where(c => !IsFinished(c.Chore, c.Last))
                .Select(c => new ChoreDto(c.Chore.Id, c.Chore.Title, c.Chore.Minutes, c.Chore.Repeat, c.Chore.Days, IsDueToday(c.Chore), c.Last?.Status)).ToList(),
            completions.Where(c => c.ChildId == child.Id && c.Status == ChoreStatus.Pending).OrderBy(c => c.CreatedAt)
                .Select(c => new ChoreRequestDto(c.Id, c.Title, c.Minutes, c.CreatedAt)).ToList(),
            entries[child.Id].OrderByDescending(e => e.Date).Take(50).Select(e => new ScreenTimeEntryDto(e.Id, e.Minutes, e.Description, e.Date)).ToList()
        )).ToList();
    }

    /// <summary>The last four weeks, newest first. Weeks start on Monday.</summary>
    public async Task<IReadOnlyList<ChildWeekDto>> GetWeeksAsync(Guid childId, CancellationToken ct)
    {
        var (today, thisWeek) = (PeriodOf(ChoreRepeat.Daily), PeriodOf(ChoreRepeat.Weekly));
        // One day more than needed, because these dates are in UTC.
        var since = Now.AddDays(-7 * Weeks - 1);
        var inUse = 0;
        IReadOnlyList<ScreenTimeEntry> entries = [];
        IReadOnlyList<ChoreCompletion> done = [];
        // Read while the child is locked, so a timer that stops now is not counted twice.
        await ChangeAsync(async () =>
        {
            inUse = UsedMinutes(await LockAsync(childId, ct));
            // Also saves the minutes of a timer that ran out, before reading them.
            await unitOfWork.SaveChangesAsync(ct);
            entries = [.. await unitOfWork.ScreenTime.FindAsync(e => e.ChildId == childId && e.Date >= since, ct)];
            done = [.. await unitOfWork.ChoreCompletions.FindAsync(c => c.ChildId == childId && c.Status == ChoreStatus.Approved && c.CreatedAt >= since, ct)];
        }, ct);

        return Enumerable.Range(0, Weeks).Select(w => thisWeek.AddDays(-7 * w)).Select(start => new ChildWeekDto(start,
            Enumerable.Range(0, 7).Select(d =>
            {
                var ofDay = entries.Where(e => DayOf(e.Date) == start.AddDays(d)).ToList();
                var used = -ofDay.Where(e => e is { Minutes: < 0, Description: UsedDescription }).Sum(e => e.Minutes);
                var removed = -ofDay.Where(e => e.Minutes < 0).Sum(e => e.Minutes) - used;
                return new ChildDayDto(done.Count(c => DayOf(c.CreatedAt) == start.AddDays(d)),
                    ofDay.Where(e => e.Minutes > 0).Sum(e => e.Minutes), used + (start.AddDays(d) == today ? inUse : 0), removed);
            }).ToList())).ToList();
    }

    private ChoreCompletion? LastOf(Chore chore, IEnumerable<ChoreCompletion> completions)
    {
        var period = PeriodOf(chore.Repeat);
        return completions.Where(c => c.ChoreId == chore.Id && c.Period == period).OrderByDescending(c => c.Status != ChoreStatus.Rejected).ThenByDescending(c => c.CreatedAt).FirstOrDefault();
    }

    private bool IsDueToday(Chore chore) => chore.Repeat != ChoreRepeat.Daily || (chore.Days >> WeekdayOf(calendar.Today) & 1) == 1;

    // Monday is 0.
    private static int WeekdayOf(DateTime date) => ((int)date.DayOfWeek + 6) % 7;

    // A chore that happens once leaves the list the day after it is done.
    private bool IsFinished(Chore chore, ChoreCompletion? last) =>
        chore.Repeat == ChoreRepeat.Once && last is { Status: ChoreStatus.Approved } && calendar.ToLocal(last.CreatedAt).Date < calendar.Today;

    private Task ChangeAsync(Func<Task> change, CancellationToken ct) => unitOfWork.InTransactionAsync(async () =>
    {
        await change();
        await unitOfWork.SaveChangesAsync(ct);
        return true;
    }, ct);

    /// <summary>Also closes a timer that ran out, so minutes given later are not consumed by it.</summary>
    private async Task<Child> LockAsync(Guid id, CancellationToken ct)
    {
        var child = await unitOfWork.Children.LockAsync(id, ct) ?? throw new KeyNotFoundException("Ese perfil ya no existe.");
        if (HasRunOut(child)) await CloseTimerAsync(child, UsedMinutes(child), EndsAt(child)!.Value, ct);
        return child;
    }

    private bool HasRunOut(Child child) => EndsAt(child) <= Now;

    private DateTime? EndsAt(Child child) => child.TimerStartedAt is { } start ? EndFrom(child, start) : null;

    /// <summary>When a timer started at that time ends: no minutes left, the daily limit, or the end of the allowed hours.</summary>
    private DateTime EndFrom(Child child, DateTime start)
    {
        var limits = LimitsOn(child, start);
        var minutes = limits.DailyLimitMinutes is { } limit ? Math.Min(child.BalanceMinutes, Math.Max(0, limit - UsedToday(child, start))) : child.BalanceMinutes;
        var end = start.AddMinutes(minutes);
        var local = calendar.ToLocal(start);
        // Friday and Sunday end at midnight when the next day has other limits.
        var changesAtMidnight = child.HasWeekendLimits && WeekdayOf(local) is (4 or 6);
        var from = limits.AllowedFromMinute ?? 0;
        if ((limits.AllowedToMinute ?? (changesAtMidnight ? MinutesPerDay : null)) is not { } to) return end;
        var time = local.TimeOfDay;
        if (time < TimeSpan.FromMinutes(from) || time >= TimeSpan.FromMinutes(to)) return start;
        var closes = start + (TimeSpan.FromMinutes(to) - time);
        return closes < end ? closes : end;
    }

    private DayLimits LimitsOn(Child child, DateTime date) => child.HasWeekendLimits && WeekdayOf(calendar.ToLocal(date)) >= 5
        ? WeekendLimits(child) : new DayLimits(child.DailyLimitMinutes, child.AllowedFromMinute, child.AllowedToMinute);

    private static DayLimits WeekendLimits(Child child) => new(child.WeekendDailyLimitMinutes, child.WeekendAllowedFromMinute, child.WeekendAllowedToMinute);

    private DateOnly DayOf(DateTime date) => DateOnly.FromDateTime(calendar.ToLocal(date));

    private int UsedToday(Child child, DateTime date) => child.UsageDay == DayOf(date) ? child.UsageDayMinutes : 0;

    private static string HourLabel(int? minute) => $"{minute / 60:00}:{minute % 60:00}";

    // A started minute counts, so stopping and starting again never gives free time.
    private int UsedMinutes(Child child)
    {
        if (child.TimerStartedAt is not { } start) return 0;
        var (now, end) = (Now, EndFrom(child, start));
        return Math.Clamp((int)Math.Ceiling(((now < end ? now : end) - start).TotalMinutes), 0, child.BalanceMinutes);
    }

    private async Task CloseTimerAsync(Child child, int minutes, DateTime date, CancellationToken ct)
    {
        var start = child.TimerStartedAt!.Value;
        (child.UsageDayMinutes, child.UsageDay) = (UsedToday(child, start) + minutes, DayOf(start));
        child.TimerStartedAt = null;
        if (minutes > 0) await RecordAsync(child, -minutes, UsedDescription, date, ct);
    }

    private async Task RecordAsync(Child child, int minutes, string description, DateTime date, CancellationToken ct)
    {
        child.BalanceMinutes += minutes;
        await unitOfWork.ScreenTime.AddAsync(new ScreenTimeEntry { ChildId = child.Id, Minutes = minutes, Description = description, Date = date }, ct);
    }
}

/// <summary>Hours are minutes since midnight. A missing value means no limit.</summary>
public record DayLimits(int? DailyLimitMinutes = null, int? AllowedFromMinute = null, int? AllowedToMinute = null);
/// <summary>Weekend is null when Saturday and Sunday have the same limits as the other days.</summary>
public record ChildDto(Guid Id, string Name, int BalanceMinutes, int? SecondsLeft, int? SecondsUsed,
    int? DailyLimitMinutes, int? AllowedFromMinute, int? AllowedToMinute, DayLimits? Weekend, int UsedTodayMinutes, int UtcOffsetMinutes, bool HasLinkedDevice, IReadOnlyList<ChoreDto> Chores, IReadOnlyList<ChoreRequestDto> Requests, IReadOnlyList<ScreenTimeEntryDto> History);
public record ChildWeekDto(DateOnly Start, IReadOnlyList<ChildDayDto> Days);
/// <summary>Earned includes extra minutes that an adult gave. Removed are minutes that an adult took away.</summary>
public record ChildDayDto(int ChoresDone, int EarnedMinutes, int UsedMinutes, int RemovedMinutes);
/// <summary>Status is null while the chore is still to be done today, this week or ever. Days are those of <see cref="Chore.Days"/>.</summary>
public record ChoreDto(Guid Id, string Title, int Minutes, ChoreRepeat Repeat, int Days, bool IsDueToday, ChoreStatus? Status);
public record ChoreRequestDto(Guid Id, string Title, int Minutes, DateTime CreatedAt);
public record ScreenTimeEntryDto(Guid Id, int Minutes, string Description, DateTime Date);
