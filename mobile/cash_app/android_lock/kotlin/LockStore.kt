package com.crisricky7.cash.lock

import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.SharedPreferences
import android.content.pm.PackageManager
import android.net.Uri
import android.provider.Settings
import android.telecom.TelecomManager
import android.util.Base64
import android.view.inputmethod.InputMethodManager
import java.security.MessageDigest
import java.security.SecureRandom
import javax.crypto.SecretKeyFactory
import javax.crypto.spec.PBEKeySpec

/** What the lock remembers on this device. It works without a connection and while the app is closed. */
class LockStore(private val context: Context) {
    val prefs: SharedPreferences = context.getSharedPreferences("cash_device_lock", Context.MODE_PRIVATE)

    private val isEnglish
        get() = context.getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
            .getString("flutter.cash_language", null) == "en"

    /** The text in the language that lib/language.dart saved. */
    fun say(spanish: String, english: String) = if (isEnglish) english else spanish

    val isConfigured get() = prefs.contains(PIN_HASH)
    val allowedApps: Set<String> get() = prefs.getStringSet(ALLOWED, emptySet())!!.toSet()

    val endsAt get() = prefs.getLong(ENDS_AT, 0)

    /** Null when the minutes are only kept on this device. */
    val remoteTimer: RemoteTimer?
        get() {
            val url = prefs.getString(URL, null) ?: return null
            val token = prefs.getString(TOKEN, null) ?: return null
            return RemoteTimer(url, token)
        }

    fun rules() = LockRules(
        isConfigured = isConfigured,
        endsAt = endsAt,
        adultUntil = prefs.getLong(ADULT_UNTIL, 0),
        allowedApps = allowedApps,
        essentialApps = essentialApps(),
        settingsApps = settingsApps(),
    )

    fun setEndsAt(millis: Long) = prefs.edit().putLong(ENDS_AT, millis).apply()
    fun setServer(url: String?, token: String?) = prefs.edit().putString(URL, url).putString(TOKEN, token).apply()
    fun setAllowed(apps: Set<String>) = prefs.edit().putStringSet(ALLOWED, apps).apply()
    fun openForAdult(millis: Long) =
        prefs.edit().putLong(ADULT_UNTIL, System.currentTimeMillis() + millis).apply()

    /** Ends the time that the PIN gave. */
    fun closeForAdult() = prefs.edit().remove(ADULT_UNTIL).apply()

    fun turnOff() = prefs.edit().clear().apply()

    fun setPin(pin: String) {
        val salt = ByteArray(16).also { SecureRandom().nextBytes(it) }
        prefs.edit()
            .putString(PIN_SALT, Base64.encodeToString(salt, Base64.NO_WRAP))
            .putString(PIN_HASH, hash(pin, salt))
            .remove(FAILURES).remove(WAIT_UNTIL)
            .apply()
    }

    /** Returns null when the PIN is right, or the reason to show. A child cannot try every PIN. */
    fun checkPin(pin: String): String? {
        val now = System.currentTimeMillis()
        val wait = prefs.getLong(WAIT_UNTIL, 0) - now
        val minutes = wait / 60_000 + 1
        if (wait > 0) return say("Demasiados intentos. Espera $minutes min.", "Too many attempts. Wait $minutes min.")
        val salt = Base64.decode(prefs.getString(PIN_SALT, "")!!, Base64.NO_WRAP)
        val expected = prefs.getString(PIN_HASH, "")!!
        if (MessageDigest.isEqual(hash(pin, salt).toByteArray(), expected.toByteArray())) {
            prefs.edit().remove(FAILURES).remove(WAIT_UNTIL).apply()
            return null
        }
        val failures = prefs.getInt(FAILURES, 0) + 1
        val edit = prefs.edit().putInt(FAILURES, failures)
        if (failures >= 5) edit.putLong(WAIT_UNTIL, now + minOf(failures - 4, 30) * 60_000L)
        edit.apply()
        return say("El PIN no es correcto.", "The PIN is not correct.")
    }

    private fun hash(pin: String, salt: ByteArray): String {
        val key = SecretKeyFactory.getInstance("PBKDF2WithHmacSHA256")
            .generateSecret(PBEKeySpec(pin.toCharArray(), salt, 50_000, 256))
        return Base64.encodeToString(key.encoded, Base64.NO_WRAP)
    }

    fun hasPermission(): Boolean {
        val enabled = Settings.Secure.getString(
            context.contentResolver, Settings.Secure.ENABLED_ACCESSIBILITY_SERVICES
        ) ?: return false
        val service = ComponentName(context, LockService::class.java)
        return enabled.split(':').any { ComponentName.unflattenFromString(it) == service }
    }

    /** The apps that a person can open, without the ones that the lock always treats the same way. */
    fun choosableApps(): List<Map<String, String>> {
        val packages = context.packageManager
        val fixed = essentialApps() + settingsApps()
        return packages.queryIntentActivities(Intent(Intent.ACTION_MAIN).addCategory(Intent.CATEGORY_LAUNCHER), 0)
            .distinctBy { it.activityInfo.packageName }
            .filter { it.activityInfo.packageName !in fixed }
            .map { mapOf("id" to it.activityInfo.packageName, "name" to it.loadLabel(packages).toString()) }
    }

    private fun essentialApps(): Set<String> {
        val dialer = (context.getSystemService(Context.TELECOM_SERVICE) as? TelecomManager)?.defaultDialerPackage
        val keyboards = (context.getSystemService(Context.INPUT_METHOD_SERVICE) as InputMethodManager)
            .enabledInputMethodList.map { it.packageName }
        val home = handlers(Intent(Intent.ACTION_MAIN).addCategory(Intent.CATEGORY_HOME))
        return (keyboards + home + listOfNotNull(dialer) + listOf(
            context.packageName, "android", "com.android.systemui", "com.android.phone",
            "com.android.server.telecom", "com.android.incallui", "com.samsung.android.incallui",
            "com.android.emergency",
        )).toSet()
    }

    private fun settingsApps(): Set<String> {
        val uninstall = Intent(Intent.ACTION_DELETE, Uri.fromParts("package", context.packageName, null))
        return (handlers(Intent(Settings.ACTION_SETTINGS)) + handlers(Intent(Settings.ACTION_ACCESSIBILITY_SETTINGS)) +
            handlers(uninstall) + "com.android.settings" - context.packageName - "android").toSet()
    }

    private fun handlers(intent: Intent): List<String> =
        context.packageManager.queryIntentActivities(intent, PackageManager.MATCH_DEFAULT_ONLY)
            .map { it.activityInfo.packageName }

    companion object {
        private const val PIN_HASH = "pin_hash"
        private const val PIN_SALT = "pin_salt"
        private const val FAILURES = "pin_failures"
        private const val WAIT_UNTIL = "pin_wait_until"
        private const val ALLOWED = "allowed_apps"
        private const val ENDS_AT = "ends_at"
        private const val URL = "server_url"
        private const val TOKEN = "server_token"
        private const val ADULT_UNTIL = "adult_until"
    }
}
