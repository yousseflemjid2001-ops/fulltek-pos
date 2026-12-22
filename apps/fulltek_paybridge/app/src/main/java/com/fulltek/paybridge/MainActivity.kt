package com.fulltek.paybridge

import android.Manifest
import android.app.Activity
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Bundle
import android.provider.Settings
import android.widget.Button
import android.widget.CheckBox
import android.widget.EditText
import android.widget.LinearLayout
import android.widget.ScrollView
import android.widget.TextView
import android.widget.Toast

class MainActivity : Activity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)

        val root = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(40, 40, 40, 40)
        }

        val title = TextView(this).apply {
            text = "📲 Full·Tek PayBridge (Push + SMS)"
            textSize = 20f
        }
        val urlInput = EditText(this).apply {
            hint = "URL API (https://api.full-tek.com/api/paybridge/ingest)"
            setText(PayBridgeUploader.getApiUrl(this@MainActivity))
        }
        val keyInput = EditText(this).apply {
            hint = "Clé PayBridge (ex: FTPB-XXXX-XXXX-XXXX)"
            setText(PayBridgeUploader.getBridgeKey(this@MainActivity))
        }
        val cbPush = CheckBox(this).apply {
            text = "🔔 Activer Notifications Push (Numéro direct Bankily/Bimbank)"
            isChecked = PayBridgeUploader.isPushEnabled(this@MainActivity)
        }
        val cbSms = CheckBox(this).apply {
            text = "💬 Activer SMS Instantanés (Code Commerçant)"
            isChecked = PayBridgeUploader.isSmsEnabled(this@MainActivity)
        }
        val cbVoice = CheckBox(this).apply {
            text = "🔊 Annonce Vocale SoundBox (AR + FR à voix haute)"
            isChecked = PayBridgeUploader.isVoiceEnabled(this@MainActivity)
        }
        val logsView = TextView(this).apply {
            text = PayBridgeUploader.getLogs(this@MainActivity).ifBlank { "En attente de paiements..." }
            textSize = 12f
        }

        val btnSave = Button(this).apply {
            text = "💾 Enregistrer Configuration"
            setOnClickListener {
                PayBridgeUploader.saveConfig(
                    this@MainActivity,
                    urlInput.text.toString(),
                    keyInput.text.toString(),
                    cbPush.isChecked,
                    cbSms.isChecked,
                    cbVoice.isChecked,
                    "BOTH"
                )
                Toast.makeText(this@MainActivity, "Configuration enregistrée !", Toast.LENGTH_SHORT).show()
            }
        }
        val btnTestVoice = Button(this).apply {
            text = "🔊 Tester la Voix SoundBox (AR + FR)"
            setOnClickListener {
                PayBridgeVoiceAnnouncer.announcePayment(
                    ctx = this@MainActivity,
                    wallet = "BIMBANK",
                    amountMru = 10.0,
                    senderName = "Test"
                )
            }
        }
        val btnNotifPerm = Button(this).apply {
            text = "1. Autoriser Accès Notifications (Push)"
            setOnClickListener {
                startActivity(Intent(Settings.ACTION_NOTIFICATION_LISTENER_SETTINGS))
            }
        }
        val btnSmsPerm = Button(this).apply {
            text = "2. Autoriser Lecture SMS (Code Commerçant)"
            setOnClickListener {
                if (checkSelfPermission(Manifest.permission.RECEIVE_SMS) != PackageManager.PERMISSION_GRANTED) {
                    requestPermissions(arrayOf(Manifest.permission.RECEIVE_SMS, Manifest.permission.READ_SMS), 101)
                } else {
                    Toast.makeText(this@MainActivity, "Permission SMS déjà accordée !", Toast.LENGTH_SHORT).show()
                }
            }
        }
        val btnRefresh = Button(this).apply {
            text = "🔄 Actualiser Journal"
            setOnClickListener {
                logsView.text = PayBridgeUploader.getLogs(this@MainActivity).ifBlank { "En attente de paiements..." }
            }
        }

        root.addView(title)
        root.addView(urlInput)
        root.addView(keyInput)
        root.addView(cbPush)
        root.addView(cbSms)
        root.addView(cbVoice)
        root.addView(btnSave)
        root.addView(btnTestVoice)
        root.addView(btnNotifPerm)
        root.addView(btnSmsPerm)
        root.addView(btnRefresh)
        root.addView(logsView)

        setContentView(ScrollView(this).apply { addView(root) })
    }
}
