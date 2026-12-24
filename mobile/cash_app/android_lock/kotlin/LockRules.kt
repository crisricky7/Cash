package com.crisricky7.cash.lock

/** Which apps a child can open right now. Kept apart from Android so that it is easy to follow. */
data class LockRules(
    val isConfigured: Boolean,
    /** Until when the child is using their minutes. */
    val endsAt: Long,
    /** Until when an adult, who typed the PIN, can use everything. */
    val adultUntil: Long,
    val allowedApps: Set<String>,
    /** Calls, the home screen, the keyboard and Cash itself. */
    val essentialApps: Set<String>,
    /** The places where the lock could be turned off. They need the PIN even while there are minutes left. */
    val settingsApps: Set<String>,
) {
    fun isBlocked(app: String, now: Long): Boolean = when {
        !isConfigured || now < adultUntil -> false
        app in settingsApps -> true
        app in essentialApps || app in allowedApps -> false
        else -> now >= endsAt
    }

    /** When the answer can change on its own, or null if it stays the same. */
    fun nextChange(now: Long): Long? = listOf(endsAt, adultUntil).filter { it > now }.minOrNull()
}
