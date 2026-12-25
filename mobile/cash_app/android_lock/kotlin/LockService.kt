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
import java.util.concurrent.Executors
import kotlin.math.abs

/** Shows the lock over an app that cannot be used now. It only learns which app is open, never what it contains. */
class LockService : AccessibilityService() {
    private lateinit var store: LockStore
    private val handler = Handler(Looper.getMainLooper())
    private val check = Runnable { checkNow() }
    private var openApp: String? = null
    private val network = Executors.newSingleThreadExecutor()
    private val askServer = Runnable {
        // With no minutes in use, it only asks while the lock is on the screen, not all day.
        if (store.endsAt > System.currentTimeMillis() || BlockActivity.isVisible) askServerNow()
    }
    private var isAsking = false

    private val onStoreChange = SharedPreferences.OnSharedPreferenceChangeListener { _, _ ->
        checkNow()
        askServerLater()
    }

    // Timers stop while the device sleeps, so the time is checked again when the screen turns on.
    private val onScreenOn = object : BroadcastReceiver() {
        override fun onReceive(context: Context, intent: Intent) {
            checkNow()
            askServerNow()
        }
    }

    override fun onServiceConnected() {
        store = LockStore(this)
        store.prefs.registerOnSharedPreferenceChangeListener(onStoreChange)
        registerReceiver(onScreenOn, IntentFilter().apply {
            addAction(Intent.ACTION_SCREEN_ON)
            addAction(Intent.ACTION_USER_PRESENT)
        })
        checkNow()
        askServerNow()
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
        if (app !in rules.settingsApps) askServerNow()
        startActivity(
            Intent(this, BlockActivity::class.java)
                .putExtra(BlockActivity.IS_SETTINGS, app in rules.settingsApps)
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP or Intent.FLAG_ACTIVITY_NO_ANIMATION)
        )
    }

    private fun askServerLater() {
        handler.removeCallbacks(askServer)
        handler.postDelayed(askServer, ASK_EVERY)
    }

    /** An adult can start or stop the timer from another device. */
    private fun askServerNow() {
        handler.removeCallbacks(askServer)
        val endsAt = store.endsAt
        if (isAsking || !store.isConfigured) return
        val timer = store.remoteTimer ?: return
        isAsking = true
        network.execute {
            val answer = runCatching { timer.secondsLeft() }
            handler.post {
                isAsking = false
                askServerLater()
                // Without an answer the known time still applies, and so does what the app saved in the meantime.
                if (answer.isFailure || store.endsAt != endsAt) return@post
                val newEnd = answer.getOrNull()?.takeIf { it > 0 }?.let { System.currentTimeMillis() + it * 1000 } ?: 0
                // The answer has whole seconds and takes a moment to arrive.
                if (abs(newEnd - endsAt) > 3000) store.setEndsAt(newEnd)
            }
        }
    }

    override fun onInterrupt() = Unit

    override fun onDestroy() {
        handler.removeCallbacksAndMessages(null)
        network.shutdownNow()
        if (::store.isInitialized) {
            store.prefs.unregisterOnSharedPreferenceChangeListener(onStoreChange)
            unregisterReceiver(onScreenOn)
        }
        super.onDestroy()
    }

    private companion object {
        const val ASK_EVERY = 20_000L
    }
}
