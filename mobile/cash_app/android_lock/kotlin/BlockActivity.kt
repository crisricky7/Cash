package com.crisricky7.cash.lock

import android.app.Activity
import android.content.Intent
import android.content.SharedPreferences
import android.graphics.Color
import android.os.Bundle
import android.text.InputType
import android.view.Gravity
import android.view.View
import android.widget.Button
import android.widget.EditText
import android.widget.LinearLayout
import android.widget.ScrollView
import android.widget.TextView

/** Covers an app that cannot be used now. It is plain Android, so it opens at once even if the app is closed. */
class BlockActivity : Activity() {
    private lateinit var title: TextView
    private lateinit var message: TextView
    private lateinit var store: LockStore
    private val appName by lazy { applicationInfo.loadLabel(packageManager).toString() }

    // An adult can start the timer from another device while this is on the screen.
    private val onStoreChange = SharedPreferences.OnSharedPreferenceChangeListener { _, _ -> closeIfOpen() }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val padding = (24 * resources.displayMetrics.density).toInt()
        store = LockStore(this)

        title = text(28f)
        message = text(17f).apply { setPadding(0, padding / 2, 0, padding) }
        val pin = EditText(this).apply {
            hint = "PIN"
            inputType = InputType.TYPE_CLASS_NUMBER or InputType.TYPE_NUMBER_VARIATION_PASSWORD
            setTextColor(Color.WHITE)
            setHintTextColor(Color.LTGRAY)
            gravity = Gravity.CENTER
            visibility = View.GONE
        }
        val error = text(15f).apply { setTextColor(Color.rgb(255, 205, 210)) }
        val adult = button(store.say("Soy la persona adulta", "I am the adult")) {}
        adult.setOnClickListener {
            if (pin.visibility == View.GONE) {
                pin.visibility = View.VISIBLE
                pin.requestFocus()
                adult.text = store.say("Abrir por 10 minutos", "Open for 10 minutes")
                return@setOnClickListener
            }
            val problem = store.checkPin(pin.text.toString())
            error.text = problem ?: ""
            if (problem == null) {
                store.openForAdult(10 * 60_000L)
                finish()
            }
        }

        val content = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            gravity = Gravity.CENTER
            setPadding(padding, padding * 2, padding, padding * 2)
            addView(title)
            addView(message)
            addView(button(store.say("Abrir $appName", "Open $appName")) {
                packageManager.getLaunchIntentForPackage(packageName)?.let(::startActivity)
                finish()
            })
            addView(button(store.say("Teléfono", "Phone")) {
                startActivity(Intent(Intent.ACTION_DIAL))
                finish()
            })
            addView(button(store.say("Ir al inicio", "Go to the home screen")) { goHome() })
            addView(pin)
            addView(adult)
            addView(error)
        }
        setContentView(ScrollView(this).apply {
            isFillViewport = true
            setBackgroundColor(Color.rgb(63, 53, 128))
            addView(content)
        })
        explain(intent)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        explain(intent)
    }

    override fun onStart() {
        super.onStart()
        isVisible = true
        store.prefs.registerOnSharedPreferenceChangeListener(onStoreChange)
        closeIfOpen()
    }

    override fun onStop() {
        isVisible = false
        store.prefs.unregisterOnSharedPreferenceChangeListener(onStoreChange)
        super.onStop()
    }

    /** The settings stay protected while minutes are being used. */
    private fun closeIfOpen() {
        if (!intent.getBooleanExtra(IS_SETTINGS, false) && store.endsAt > System.currentTimeMillis()) finish()
    }

    private fun explain(intent: Intent) {
        val isSettings = intent.getBooleanExtra(IS_SETTINGS, false)
        title.text = if (isSettings) store.say("Ajustes protegidos", "Protected settings")
        else store.say("Ahora no puedes usar esta app", "You cannot use this app now")
        message.text = if (isSettings) store.say(
            "Pide a una persona adulta que escriba su PIN.", "Ask an adult to type their PIN."
        ) else store.say(
            "Abre $appName para usar tus minutos o para ganar más con tus tareas.",
            "Open $appName to use your minutes, or to earn more with your chores.",
        )
    }

    private fun goHome() {
        startActivity(Intent(Intent.ACTION_MAIN).addCategory(Intent.CATEGORY_HOME).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
        finish()
    }

    // Going back would return to the blocked app.
    @Deprecated("Deprecated in Java")
    override fun onBackPressed() = goHome()

    private fun text(size: Float) = TextView(this).apply {
        textSize = size
        setTextColor(Color.WHITE)
        gravity = Gravity.CENTER
    }

    private fun button(label: String, onClick: () -> Unit) = Button(this).apply {
        text = label
        isAllCaps = false
        setOnClickListener { onClick() }
    }

    companion object {
        const val IS_SETTINGS = "is_settings"

        var isVisible = false
            private set
    }
}
