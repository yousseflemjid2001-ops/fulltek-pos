package com.fulltek.paybridge

import android.content.Context
import android.media.AudioManager
import android.media.ToneGenerator
import android.os.Handler
import android.os.Looper
import android.speech.tts.TextToSpeech
import java.util.Locale

/**
 * Full·Tek SoundBox Vocale intégrée :
 * Annonce automatiquement à voix haute (FR, AR ou FR+AR) chaque paiement vérifié
 * reçu sur Bankily, Bimbank, Sedad, Masrivi ou Click — sans boîtier externe !
 */
object PayBridgeVoiceAnnouncer {
    private var tts: TextToSpeech? = null
    private var ready = false
    private val mainHandler = Handler(Looper.getMainLooper())
    private val pendingQueue = mutableListOf<Pair<String, Locale>>()

    private fun ensureInit(ctx: Context) {
        if (tts != null) return
        mainHandler.post {
            if (tts != null) return@post
            tts = TextToSpeech(ctx.applicationContext) { status ->
                ready = (status == TextToSpeech.SUCCESS)
                if (ready) {
                    flushQueue()
                }
            }
        }
    }

    private fun flushQueue() {
        val engine = tts ?: return
        while (pendingQueue.isNotEmpty()) {
            val (phrase, locale) = pendingQueue.removeAt(0)
            engine.language = locale
            engine.speak(phrase, TextToSpeech.QUEUE_ADD, null, "ft_pb_${System.nanoTime()}")
        }
    }

    private fun walletNameAr(code: String): String = when (code.uppercase()) {
        "BANKILY" -> "بنكيلي"
        "BIMBANK" -> "بيم بنك"
        "SEDAD" -> "سداد"
        "MASRIVI" -> "مصرفي"
        "CLICK" -> "كليك"
        else -> code
    }

    private fun walletNameFr(code: String): String = when (code.uppercase()) {
        "BANKILY" -> "Bankily"
        "BIMBANK" -> "Bimbank"
        "SEDAD" -> "Sedad"
        "MASRIVI" -> "Masrivi"
        "CLICK" -> "Click"
        else -> code
    }

    fun announcePayment(
        ctx: Context,
        wallet: String,
        amountMru: Double,
        senderName: String = ""
    ) {
        if (!PayBridgeUploader.isVoiceEnabled(ctx)) return
        val lang = PayBridgeUploader.getVoiceLang(ctx) // "AR" | "FR" | "BOTH"
        val amtStr = if (amountMru % 1.0 == 0.0) amountMru.toLong().toString() else String.format(Locale.US, "%.1f", amountMru)

        // Play crisp confirmation chime first
        try {
            val tg = ToneGenerator(AudioManager.STREAM_NOTIFICATION, 100)
            tg.startTone(ToneGenerator.TONE_PROP_ACK, 260)
            mainHandler.postDelayed({ try { tg.release() } catch (_: Exception) {} }, 400)
        } catch (_: Exception) {}

        val phrases = mutableListOf<Pair<String, Locale>>()
        if (lang == "AR" || lang == "BOTH") {
            val wAr = walletNameAr(wallet)
            phrases.add("تم استلام مبلغ $amtStr أوقية عبر $wAr" to Locale("ar"))
        }
        if (lang == "FR" || lang == "BOTH") {
            val wFr = walletNameFr(wallet)
            val fromPart = if (senderName.isNotBlank()) " de $senderName" else ""
            phrases.add("Paiement reçu, $amtStr ouguiyas sur $wFr$fromPart" to Locale.FRENCH)
        }

        mainHandler.post {
            ensureInit(ctx)
            pendingQueue.addAll(phrases)
            if (ready) {
                flushQueue()
            }
        }
    }
}
