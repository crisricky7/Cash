using Cash.Domain.Interfaces;

namespace Cash.Domain.Entities;

/// <summary>A child who earns screen time with chores. Children have no account and never see the household's money.</summary>
public class Child : IHouseholdOwned
{
    public Guid Id { get; set; } = Guid.NewGuid();
    public Guid HouseholdId { get; set; }
    public string Name { get; set; } = string.Empty;
    // Always the sum of the screen time entries.
    public int BalanceMinutes { get; set; }
    // Set while the child is using screen time.
    public DateTime? TimerStartedAt { get; set; }
    // Limits an adult can set. Null means no limit.
    public int? DailyLimitMinutes { get; set; }
    // The hours when minutes can be used, in minutes since local midnight. Both are set, or neither.
    public int? AllowedFromMinute { get; set; }
    public int? AllowedToMinute { get; set; }
    // When it is on, Saturday and Sunday use these limits instead. All null means no limits on those days.
    public bool HasWeekendLimits { get; set; }
    public int? WeekendDailyLimitMinutes { get; set; }
    public int? WeekendAllowedFromMinute { get; set; }
    public int? WeekendAllowedToMinute { get; set; }
    // Minutes used on UsageDay, for the daily limit. A timer counts for the day it started.
    public DateOnly? UsageDay { get; set; }
    public int UsageDayMinutes { get; set; }
    // Hash of the code that links a device. It works once.
    public string? LinkCodeHash { get; set; }
    public DateTime? LinkCodeExpiresAt { get; set; }
    public bool HasLinkedDevice { get; set; }
    // Devices linked with an earlier version stop working.
    public int SessionVersion { get; set; }
    public DateTime CreatedAt { get; set; } = DateTime.UtcNow;
}
