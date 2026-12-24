package com.crisricky7.cash.lock

import java.net.HttpURLConnection
import java.net.URL
import org.json.JSONObject

/** Asks the household's server for the child's timer, which an adult can stop from another device while the app is closed. */
class RemoteTimer(private val url: String, private val token: String) {
    /** The seconds left, or null when the timer is stopped. Fails without an answer from the server. */
    fun secondsLeft(): Long? {
        val connection = URL("$url/api/child").openConnection() as HttpURLConnection
        try {
            connection.connectTimeout = 15_000
            connection.readTimeout = 15_000
            connection.setRequestProperty("Authorization", "Bearer $token")
            val child = JSONObject(connection.inputStream.bufferedReader().use { it.readText() })
            return if (child.isNull("secondsLeft")) null else child.getLong("secondsLeft")
        } finally {
            connection.disconnect()
        }
    }
}
