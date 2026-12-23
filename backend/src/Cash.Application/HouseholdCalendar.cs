namespace Cash.Application;

/// <summary>Months start and end at local midnight, not at UTC midnight. Ecuador is UTC-5.</summary>
public class HouseholdCalendar(TimeZoneInfo timeZone, TimeProvider clock)
{
    public DateTime Today => TimeZoneInfo.ConvertTime(clock.GetUtcNow(), timeZone).Date;

    public (DateTime FromUtc, DateTime ToUtc) MonthRange(int year, int month)
    {
        if (year is < 2000 or > 2100 || month is < 1 or > 12)
            throw new Domain.InvalidRequestException("El mes no es válido.");
        var start = new DateTime(year, month, 1);
        return (TimeZoneInfo.ConvertTimeToUtc(start, timeZone), TimeZoneInfo.ConvertTimeToUtc(start.AddMonths(1), timeZone));
    }

    public DateTime ToLocal(DateTime utc) => TimeZoneInfo.ConvertTimeFromUtc(utc, timeZone);
}
