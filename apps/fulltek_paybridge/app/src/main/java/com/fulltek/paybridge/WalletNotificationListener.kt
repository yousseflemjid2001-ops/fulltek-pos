package com.fulltek.paybridge

import android.app.Notification
import android.service.notification.NotificationListenerService
import android.service.notification.StatusBarNotification

/**
 * Moteur 1 : Écoute en temps réel les Notifications Push officielles
 * Bankily, Bimbank Mobile, Sedad, Masrivi, Click (FR + AR).
 */
class WalletNotificationListener : NotificationListenerService() {

    private val knownKeywords = listOf(
        "bankily", "بنكيلي", "bpm",
        "bimbank", "بيم بنك",
        "sedad", "سداد",
        "masrivi", "مصرفي",
        "click", "كليك"
    )

    override fun onNotificationPosted(sbn: StatusBarNotification?) {
        if (sbn == null) return
        if (!PayBridgeUploader.isPushEnabled(applicationContext)) return

        val pkg = sbn.packageName ?: ""
        val appLabel = try {
            val ai = applicationContext.packageManager.getApplicationInfo(pkg, 0)
            applicationContext.packageManager.getApplicationLabel(ai)?.toString()?.trim() ?: ""
        } catch (_: Exception) { "" }
        val extras = sbn.notification?.extras ?: return
        val title = extras.getCharSequence(Notification.EXTRA_TITLE)?.toString()?.trim() ?: ""
        val bigText = extras.getCharSequence(Notification.EXTRA_BIG_TEXT)?.toString()?.trim()
        val text = extras.getCharSequence(Notification.EXTRA_TEXT)?.toString()?.trim() ?: ""
        val body = if (!bigText.isNullOrBlank()) bigText else text
        if (body.isBlank()) return

        val combined = "$appLabel $pkg $title $body".lowercase()
        if (knownKeywords.none { combined.contains(it) }) return

        val fullTitle = if (appLabel.isNotBlank() && !title.contains(appLabel, ignoreCase = true)) {
            "$appLabel · $title"
        } else {
            title
        }

        PayBridgeUploader.sendEvent(
            ctx = applicationContext,
            source = "PUSH",
            packageName = pkg,
            senderAddress = appLabel,
            title = fullTitle,
            body = body
        )
    }
}
