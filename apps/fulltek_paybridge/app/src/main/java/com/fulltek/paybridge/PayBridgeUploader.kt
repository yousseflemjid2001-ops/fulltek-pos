package com.fulltek.paybridge

import android.content.Context
import org.json.JSONObject
import java.io.OutputStreamWriter
import java.net.HttpURLConnection
import java.net.URL
import java.util.concurrent.Executors

object PayBridgeUploader {
    private const val PREFS = "fulltek_paybridge_prefs"
    private val executor = Executors.newSingleThreadExecutor()

    fun getApiUrl(ctx: Context): String =
        ctx.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
            .getString("api_url", "https://api.full-tek.com/api/paybridge/ingest")
            ?: "https://api.full-tek.com/api/paybridge/ingest"

    fun getBridgeKey(ctx: Context): String =
        ctx.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
            .getString("bridge_key", "") ?: ""

    fun isPushEnabled(ctx: Context): Boolean =
        ctx.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
            .getBoolean("push_enabled", true)

    fun isSmsEnabled(ctx: Context): Boolean =
        ctx.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
            .getBoolean("sms_enabled", true)

    fun isVoiceEnabled(ctx: Context): Boolean =
        ctx.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
            .getBoolean("voice_enabled", true)

    fun getVoiceLang(ctx: Context): String =
        ctx.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
            .getString("voice_lang", "BOTH") ?: "BOTH"

    fun saveConfig(
        ctx: Context,
        apiUrl: String,
        bridgeKey: String,
        pushEnabled: Boolean,
        smsEnabled: Boolean,
        voiceEnabled: Boolean = true,
        voiceLang: String = "BOTH"
    ) {
        ctx.getSharedPreferences(PREFS, Context.MODE_PRIVATE).edit()
            .putString("api_url", apiUrl.trim())
            .putString("bridge_key", bridgeKey.trim())
            .putBoolean("push_enabled", pushEnabled)
            .putBoolean("sms_enabled", smsEnabled)
            .putBoolean("voice_enabled", voiceEnabled)
            .putString("voice_lang", voiceLang)
            .apply()
    }

    fun appendLog(ctx: Context, line: String) {
        val prefs = ctx.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
        val prev = prefs.getString("logs", "") ?: ""
        val lines = (listOf(line) + prev.split("\n").filter { it.isNotBlank() }).take(30)
        prefs.edit().putString("logs", lines.joinToString("\n")).apply()
    }

    fun getLogs(ctx: Context): String =
        ctx.getSharedPreferences(PREFS, Context.MODE_PRIVATE).getString("logs", "") ?: ""

    fun sendEvent(
        ctx: Context,
        source: String, // PUSH | SMS
        packageName: String,
        senderAddress: String,
        title: String,
        body: String
    ) {
        val key = getBridgeKey(ctx)
        val endpoint = getApiUrl(ctx)
        if (key.isBlank() || endpoint.isBlank()) return

        executor.execute {
            try {
                val payload = JSONObject().apply {
                    put("source", source)
                    put("packageName", packageName)
                    put("senderAddress", senderAddress)
                    put("title", title)
                    put("body", body)
                }
                val conn = (URL(endpoint).openConnection() as HttpURLConnection).apply {
                    requestMethod = "POST"
                    connectTimeout = 7000
                    readTimeout = 7000
                    doOutput = true
                    setRequestProperty("Content-Type", "application/json; charset=UTF-8")
                    setRequestProperty("X-PayBridge-Key", key)
                }
                OutputStreamWriter(conn.outputStream, Charsets.UTF_8).use {
                    it.write(payload.toString())
                }
                val code = conn.responseCode
                val resp = try {
                    (if (code in 200..299) conn.inputStream else conn.errorStream)
                        ?.bufferedReader()?.readText() ?: ""
                } catch (_: Exception) {
                    ""
                }
                conn.disconnect()
                appendLog(ctx, "[$source] HTTP $code · $title -> ${resp.take(120)}")
                if (code == 201 && resp.isNotBlank()) {
                    try {
                        val json = JSONObject(resp)
                        if (json.optBoolean("ok", false)) {
                            val ev = json.optJSONObject("event")
                            if (ev != null) {
                                PayBridgeVoiceAnnouncer.announcePayment(
                                    ctx = ctx,
                                    wallet = ev.optString("wallet", ""),
                                    amountMru = ev.optDouble("amountMru", 0.0),
                                    senderName = ev.optString("senderName", "")
                                )
                            }
                        }
                    } catch (_: Exception) {}
                }
            } catch (e: Exception) {
                appendLog(ctx, "[$source] ERREUR: ${e.message}")
            }
        }
    }
}
