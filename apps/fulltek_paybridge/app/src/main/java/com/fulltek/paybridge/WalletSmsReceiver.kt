package com.fulltek.paybridge

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.provider.Telephony

/**
 * Moteur 2 : Écoute les SMS instantanés des comptes Code Commerçant
 * (Bankily Marchand / B-Pay, Masrivi, Sedad, Bimbank, Click).
 */
class WalletSmsReceiver : BroadcastReceiver() {

    private val knownSendersOrTerms = listOf(
        "bankily", "بنكيلي", "bpm", "b-pay",
        "bimbank", "بيم بنك",
        "sedad", "سداد",
        "masrivi", "مصرفي",
        "click", "كليك"
    )

    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action != Telephony.Sms.Intents.SMS_RECEIVED_ACTION) return
        if (!PayBridgeUploader.isSmsEnabled(context)) return

        val messages = Telephony.Sms.Intents.getMessagesFromIntent(intent)
        if (messages.isEmpty()) return

        val sender = messages.firstOrNull()?.originatingAddress ?: ""
        val fullBody = messages.joinToString("") { it.messageBody ?: "" }.trim()
        if (fullBody.isBlank()) return

        val combined = "$sender $fullBody".lowercase()
        if (knownSendersOrTerms.none { combined.contains(it) }) return

        PayBridgeUploader.sendEvent(
            ctx = context.applicationContext,
            source = "SMS",
            packageName = "android.sms",
            senderAddress = sender,
            title = "SMS $sender",
            body = fullBody
        )
    }
}
