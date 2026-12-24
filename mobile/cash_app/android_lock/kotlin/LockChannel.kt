package com.crisricky7.cash.lock

import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Handler
import android.os.Looper
import android.provider.Settings
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.Executors

/** Connects the lock to lib/device_lock.dart. */
class LockChannel(private val context: Context, messenger: BinaryMessenger) {
    private val store = LockStore(context)
    // Hashing a PIN and listing the apps take a moment.
    private val background = Executors.newSingleThreadExecutor()
    private val main = Handler(Looper.getMainLooper())

    init {
        MethodChannel(messenger, "cash/device_lock").setMethodCallHandler(::handle)
    }

    private fun handle(call: MethodCall, result: MethodChannel.Result) {
        background.execute {
            val answer = runCatching { answer(call) }
            main.post {
                answer.fold(
                    { if (it === NOT_IMPLEMENTED) result.notImplemented() else result.success(it) },
                    { result.error("lock", it.message, null) },
                )
            }
        }
    }

    private fun answer(call: MethodCall): Any? {
        when (call.method) {
            "status" -> return mapOf(
                "configured" to store.isConfigured,
                "permission" to store.hasPermission(),
                "allowed" to store.allowedApps.toList(),
            )
            "apps" -> return store.choosableApps()
            "checkPin" -> return store.checkPin(call.argument<String>("pin")!!)
            "setPin" -> store.setPin(call.argument<String>("pin")!!)
            "setAllowed" -> store.setAllowed(call.argument<List<String>>("apps")!!.toSet())
            "setEndsAt" -> {
                store.setServer(call.argument("url"), call.argument("token"))
                store.setEndsAt(call.argument<Number>("millis")!!.toLong())
            }
            "lockNow" -> store.closeForAdult()
            "turnOff" -> store.turnOff()
            "openPermission" -> openSettings(Intent(Settings.ACTION_ACCESSIBILITY_SETTINGS))
            "openAppInfo" -> openSettings(
                Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.fromParts("package", context.packageName, null))
            )
            else -> return NOT_IMPLEMENTED
        }
        return null
    }

    /** The adult already typed the PIN to get here. */
    private fun openSettings(intent: Intent) {
        store.openForAdult(10 * 60_000L)
        context.startActivity(intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
    }

    private companion object {
        val NOT_IMPLEMENTED = Any()
    }
}
