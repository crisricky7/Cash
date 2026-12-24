package com.crisricky7.cash.lock

import android.accessibilityservice.AccessibilityService
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.SharedPreferences
import android.os.Handler
import android.os.Looper
import android.view.accessibility.AccessibilityEvent

/** Shows the lock over an app that cannot be used now. It only learns which app is open, never what it contains. */
class LockService : AccessibilityService() {
    private lateinit var store: LockStore
    private val handler = Handler(Looper.getMainLooper())
    private val check = Runnable { checkNow() }
    private var openApp: String? = null

    private val onStoreChange = SharedPreferences.OnSharedPreferenceChangeListener { _, _ -> checkNow() }

    // Timers stop while the device sleeps, so the time is checked again when the screen turns on.
    private val onScreenOn = object : BroadcastReceiver() {
        override fun onReceive(context: Context, intent: Intent) = checkNow()
    }

    override fun onServiceConnected() {
        store = LockStore(this)
        store.prefs.registerOnSharedPreferenceChangeListener(onStoreChange)
        registerReceiver(onScreenOn, IntentFilter().apply {
            addAction(Intent.ACTION_SCREEN_ON)
            addAction(Intent.ACTION_USER_PRESENT)
        })
        checkNow()
    }

    override fun onAccessibilityEvent(event: AccessibilityEvent) {
        if (event.eventType != AccessibilityEvent.TYPE_WINDOW_STATE_CHANGED) return
        val app = event.packageName?.toString() ?: return
        // The notification shade and the keyboard open over an app, which is still there.
        if (app == "com.android.systemui" || event.className?.startsWith("android.inputmethodservice.") == true) return
        openApp = app
        checkNow()
    }

    private fun checkNow() {
        handler.removeCallbacks(check)
        val now = System.currentTimeMillis()
        val rules = store.rules()
        rules.nextChange(now)?.let { handler.postDelayed(check, it - now + 50) }
        val app = openApp ?: return
        if (!rules.isBlocked(app, now)) return
        startActivity(
            Intent(this, BlockActivity::class.java)
                .putExtra(BlockActivity.IS_SETTINGS, app in rules.settingsApps)
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP or Intent.FLAG_ACTIVITY_NO_ANIMATION)
        )
    }

    override fun onInterrupt() = Unit

    override fun onDestroy() {
        handler.removeCallbacks(check)
        if (::store.isInitialized) {
            store.prefs.unregisterOnSharedPreferenceChangeListener(onStoreChange)
            unregisterReceiver(onScreenOn)
        }
        super.onDestroy()
    }
}
