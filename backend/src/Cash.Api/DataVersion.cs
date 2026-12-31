using Cash.Application;

namespace Cash.Api;

/// <summary>
/// Tells the app whether there may be something new to load, so it does not download everything each minute.
/// It counts the requests that can write, of every household together. The count is in memory, so it only works with one API process.
/// </summary>
public class DataVersion(HouseholdCalendar calendar)
{
    public const string Path = "/api/version";

    private readonly Guid _start = Guid.NewGuid();
    private long _changes;

    // Answers also change with the day: this month's totals, the bills to pay and today's chores.
    public string Current => $"{_start:N}-{Interlocked.Read(ref _changes)}-{calendar.Today:yyyyMMdd}";

    public async Task CountAsync(HttpContext context, RequestDelegate next)
    {
        if (HttpMethods.IsGet(context.Request.Method))
        {
            await next(context);
            return;
        }
        // Also before: whoever loads the data halfway sees the old one, and must find another version later.
        Interlocked.Increment(ref _changes);
        try
        {
            await next(context);
        }
        finally
        {
            Interlocked.Increment(ref _changes);
        }
    }
}
