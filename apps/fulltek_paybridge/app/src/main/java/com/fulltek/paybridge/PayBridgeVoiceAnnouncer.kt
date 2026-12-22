package com.fulltek.paybridge

import android.content.Context
import android.media.AudioAttributes
import android.media.AudioManager
import android.media.ToneGenerator
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.speech.tts.TextToSpeech
import android.speech.tts.UtteranceProgressListener
import android.speech.tts.Voice
import java.util.Locale

/**
 * Full·Tek SoundBox Vocale HD :
 * - Utilise le canal AUDIO MEDIA (haut-parleur HD clair, pas le canal appel/notif).
 * - Sélectionne la meilleure voix haute qualité disponible pour l'Arabe (ar-SA/ar) et le Français (fr-FR).
 * - Enchaîne proprement Arabe PUIS Français via UtteranceProgressListener (sans jamais écraser la langue).
 */
object PayBridgeVoiceAnnouncer {
    private var tts: TextToSpeech? = null
    private var ready = false
    private var speaking = false
    private val mainHandler = Handler(Looper.getMainLooper())
    private val queue = mutableListOf<Pair<String, String>>() // (phrase, "ar" | "fr")

    private fun ensureInit(ctx: Context) {
        if (tts != null) return
        mainHandler.post {
            if (tts != null) return@post
            tts = TextToSpeech(ctx.applicationContext) { status ->
                ready = (status == TextToSpeech.SUCCESS)
                if (ready) {
                    val engine = tts ?: return@TextToSpeech
                    engine.setAudioAttributes(
                        AudioAttributes.Builder()
                            .setUsage(AudioAttributes.USAGE_MEDIA)
                            .setContentType(AudioAttributes.CONTENT_TYPE_SPEECH)
                            .build()
                    )
                    engine.setSpeechRate(0.94f)
                    engine.setPitch(1.02f)
                    engine.setOnUtteranceProgressListener(object : UtteranceProgressListener() {
                        override fun onStart(utteranceId: String?) {}
                        override fun onDone(utteranceId: String?) {
                            mainHandler.post {
                                speaking = false
                                playNext()
                            }
                        }
                        @Deprecated("Deprecated in Java")
                        override fun onError(utteranceId: String?) {
                            mainHandler.post {
                                speaking = false
                                playNext()
                            }
                        }
                        override fun onError(utteranceId: String?, errorCode: Int) {
                            mainHandler.post {
                                speaking = false
                                playNext()
                            }
                        }
                    })
                    playNext()
                }
            }
        }
    }

    private fun pickBestVoice(engine: TextToSpeech, langPrefix: String): Voice? {
        return try {
            val all = engine.voices ?: return null
            val matching = all.filter { v ->
                v.locale != null &&
                    v.locale.language.equals(langPrefix, ignoreCase = true) &&
                    !v.isNetworkConnectionRequired
            }
            val pool = if (matching.isNotEmpty()) matching else all.filter { v ->
                v.locale != null && v.locale.language.equals(langPrefix, ignoreCase = true)
            }
            pool.maxByOrNull { v ->
                var score = v.quality
                if (langPrefix == "ar" && v.locale.country.equals("SA", ignoreCase = true)) score += 50
                if (langPrefix == "fr" && v.locale.country.equals("FR", ignoreCase = true)) score += 50
                if (!v.isNetworkConnectionRequired) score += 20
                score
            }
        } catch (_: Exception) {
            null
        }
    }

    private fun playNext() {
        val engine = tts ?: return
        if (!ready || speaking || queue.isEmpty()) return
        val (phrase, langCode) = queue.removeAt(0)
        speaking = true

        val targetLocale = if (langCode == "ar") Locale("ar", "SA") else Locale.FRANCE
        val bestVoice = pickBestVoice(engine, langCode)
        var langSupported = false
        if (bestVoice != null) {
            engine.voice = bestVoice
            langSupported = true
        } else {
            val res = engine.setLanguage(targetLocale)
            if (res != TextToSpeech.LANG_MISSING_DATA && res != TextToSpeech.LANG_NOT_SUPPORTED) {
                langSupported = true
            } else if (langCode == "ar") {
                val res2 = engine.setLanguage(Locale("ar"))
                langSupported = (res2 != TextToSpeech.LANG_MISSING_DATA && res2 != TextToSpeech.LANG_NOT_SUPPORTED)
            }
        }

        if (!langSupported) {
            speaking = false
            playNext()
            return
        }

        val params = Bundle().apply {
            putFloat(TextToSpeech.Engine.KEY_PARAM_VOLUME, 1.0f)
            putInt(TextToSpeech.Engine.KEY_PARAM_STREAM, AudioManager.STREAM_MUSIC)
        }
        engine.speak(phrase, TextToSpeech.QUEUE_FLUSH, params, "ft_pb_${System.nanoTime()}")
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

        // Crisp HD chime on STREAM_MUSIC
        try {
            val tg = ToneGenerator(AudioManager.STREAM_MUSIC, 90)
            tg.startTone(ToneGenerator.TONE_PROP_ACK, 200)
            mainHandler.postDelayed({ try { tg.release() } catch (_: Exception) {} }, 350)
        } catch (_: Exception) {}

        val items = mutableListOf<Pair<String, String>>()
        if (lang == "AR" || lang == "BOTH") {
            val wAr = walletNameAr(wallet)
            items.add("تم استلام مبلغ $amtStr أوقية عبر $wAr" to "ar")
        }
        if (lang == "FR" || lang == "BOTH") {
            val wFr = walletNameFr(wallet)
            val fromPart = if (senderName.isNotBlank()) " de $senderName" else ""
            items.add("Paiement reçu, $amtStr ouguiyas sur $wFr$fromPart" to "fr")
        }

        mainHandler.postDelayed({
            ensureInit(ctx)
            queue.addAll(items)
            if (ready && !speaking) {
                playNext()
            }
        }, 250)
    }
}
