package com.fulltek.delivery

import android.Manifest
import android.annotation.SuppressLint
import android.app.Activity
import android.app.AlertDialog
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.graphics.Color
import android.graphics.drawable.GradientDrawable
import android.net.Uri
import android.os.Bundle
import android.view.Gravity
import android.view.View
import android.view.ViewGroup
import android.webkit.GeolocationPermissions
import android.webkit.PermissionRequest
import android.webkit.WebChromeClient
import android.webkit.WebResourceRequest
import android.webkit.WebSettings
import android.webkit.WebView
import android.webkit.WebViewClient
import android.widget.Button
import android.widget.EditText
import android.widget.FrameLayout
import android.widget.LinearLayout
import android.widget.ScrollView
import android.widget.TextView
import org.json.JSONObject
import java.net.HttpURLConnection
import java.net.URL
import java.util.concurrent.Executors

class MainActivity : Activity() {

    companion object {
        private const val PREFS = "fulltek_delivery_prefs"
        private const val KEY_SAVED_SLUG = "saved_store_slug"
        private const val BASE_API = "https://api.full-tek.com"
    }

    private lateinit var rootFrame: FrameLayout
    private lateinit var webView: WebView
    private lateinit var selectorOverlay: ScrollView
    private lateinit var storesListContainer: LinearLayout
    private lateinit var switchPill: TextView
    private val executor = Executors.newSingleThreadExecutor()

    @SuppressLint("SetJavaScriptEnabled")
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        window.statusBarColor = Color.parseColor("#070B14")
        window.navigationBarColor = Color.parseColor("#070B14")

        rootFrame = FrameLayout(this).apply {
            setBackgroundColor(Color.parseColor("#070B14"))
        }

        webView = WebView(this).apply {
            setBackgroundColor(Color.parseColor("#070B14"))
            settings.apply {
                javaScriptEnabled = true
                domStorageEnabled = true
                databaseEnabled = true
                mediaPlaybackRequiresUserGesture = false
                allowFileAccess = true
                setGeolocationEnabled(true)
                cacheMode = WebSettings.LOAD_DEFAULT
            }
            webViewClient = object : WebViewClient() {
                override fun shouldOverrideUrlLoading(view: WebView?, request: WebResourceRequest?): Boolean {
                    val u = request?.url ?: return false
                    val scheme = (u.scheme ?: "").lowercase()
                    if (scheme == "http" || scheme == "https") {
                        if (u.host?.contains("wa.me") == true || u.host?.contains("whatsapp.com") == true) {
                            try {
                                startActivity(Intent(Intent.ACTION_VIEW, u))
                                return true
                            } catch (_: Exception) {}
                        }
                        return false
                    }
                    try {
                        startActivity(Intent(Intent.ACTION_VIEW, u))
                    } catch (_: Exception) {}
                    return true
                }
            }
            webChromeClient = object : WebChromeClient() {
                override fun onGeolocationPermissionsShowPrompt(
                    origin: String?,
                    callback: GeolocationPermissions.Callback?
                ) {
                    if (checkSelfPermission(Manifest.permission.ACCESS_FINE_LOCATION) != PackageManager.PERMISSION_GRANTED) {
                        requestPermissions(arrayOf(Manifest.permission.ACCESS_FINE_LOCATION, Manifest.permission.ACCESS_COARSE_LOCATION), 201)
                    }
                    callback?.invoke(origin, true, false)
                }

                override fun onPermissionRequest(request: PermissionRequest?) {
                    if (request == null) return
                    if (checkSelfPermission(Manifest.permission.RECORD_AUDIO) != PackageManager.PERMISSION_GRANTED) {
                        requestPermissions(arrayOf(Manifest.permission.RECORD_AUDIO), 202)
                    }
                    request.grant(request.resources)
                }
            }
        }

        // Discreet floating pill to switch restaurant anytime
        switchPill = TextView(this).apply {
            text = "🏪 Restaurants"
            textSize = 11.5f
            setTextColor(Color.WHITE)
            setPadding(26, 12, 26, 12)
            background = GradientDrawable().apply {
                setColor(Color.parseColor("#CC064E3B"))
                cornerRadius = 999f
                setStroke(2, Color.parseColor("#34D399"))
            }
            visibility = View.GONE
            setOnClickListener { showSelector() }
        }
        val pillLp = FrameLayout.LayoutParams(
            ViewGroup.LayoutParams.WRAP_CONTENT,
            ViewGroup.LayoutParams.WRAP_CONTENT
        ).apply {
            gravity = Gravity.BOTTOM or Gravity.START
            setMargins(24, 24, 24, 210)
        }

        selectorOverlay = buildSelectorOverlay()

        rootFrame.addView(webView, FrameLayout.LayoutParams(
            ViewGroup.LayoutParams.MATCH_PARENT,
            ViewGroup.LayoutParams.MATCH_PARENT
        ))
        rootFrame.addView(switchPill, pillLp)
        rootFrame.addView(selectorOverlay, FrameLayout.LayoutParams(
            ViewGroup.LayoutParams.MATCH_PARENT,
            ViewGroup.LayoutParams.MATCH_PARENT
        ))

        setContentView(rootFrame)

        // Deep link support: https://api.full-tek.com/m/<slug>
        val intentSlug = extractSlugFromIntent(intent)
        val savedSlug = getSharedPreferences(PREFS, Context.MODE_PRIVATE)
            .getString(KEY_SAVED_SLUG, "") ?: ""

        when {
            intentSlug.isNotBlank() -> openRestaurant(intentSlug)
            savedSlug.isNotBlank() -> openRestaurant(savedSlug)
            else -> showSelector()
        }
    }

    private fun extractSlugFromIntent(i: Intent?): String {
        val data: Uri = i?.data ?: return ""
        val segs = data.pathSegments ?: return ""
        if (segs.size >= 2 && segs[0] == "m") {
            return segs[1].trim()
        }
        return ""
    }

    private fun buildSelectorOverlay(): ScrollView {
        val scroll = ScrollView(this).apply {
            setBackgroundColor(Color.parseColor("#070B14"))
        }
        val container = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(48, 72, 48, 64)
        }

        val badge = TextView(this).apply {
            text = "🍽️ FULL·TEK LIVRAISON"
            textSize = 12f
            setTextColor(Color.parseColor("#34D399"))
        }
        val title = TextView(this).apply {
            text = "Choisissez votre Restaurant"
            textSize = 24f
            setTextColor(Color.WHITE)
            setPadding(0, 10, 0, 6)
        }
        val sub = TextView(this).apply {
            text = "اختر المطعم واطلب مباشرة للتوصيل أو الاستلام · Commandez en direct sans intermédiaire"
            textSize = 13f
            setTextColor(Color.parseColor("#94A3B8"))
            setPadding(0, 0, 0, 32)
        }

        val codeBox = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            setPadding(0, 0, 0, 28)
        }
        val codeInput = EditText(this).apply {
            hint = "Code restaurant (ex: taha)"
            setHintTextColor(Color.parseColor("#64748B"))
            setTextColor(Color.WHITE)
            setSingleLine(true)
            setPadding(32, 24, 32, 24)
            background = GradientDrawable().apply {
                setColor(Color.parseColor("#10182B"))
                cornerRadius = 24f
                setStroke(2, Color.parseColor("#334155"))
            }
            layoutParams = LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f).apply {
                marginEnd = 16
            }
        }
        val btnOpenCode = Button(this).apply {
            text = "Ouvrir →"
            setTextColor(Color.WHITE)
            background = GradientDrawable().apply {
                setColor(Color.parseColor("#059669"))
                cornerRadius = 24f
            }
            setOnClickListener {
                val c = codeInput.text.toString().trim()
                if (c.isNotEmpty()) openRestaurant(c)
            }
        }
        codeBox.addView(codeInput)
        codeBox.addView(btnOpenCode)

        val listHeader = TextView(this).apply {
            text = "Restaurants disponibles en ligne :"
            textSize = 14f
            setTextColor(Color.parseColor("#CBD5E1"))
            setPadding(0, 8, 0, 18)
        }

        storesListContainer = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
        }

        container.addView(badge)
        container.addView(title)
        container.addView(sub)
        container.addView(codeBox)
        container.addView(listHeader)
        container.addView(storesListContainer)
        scroll.addView(container)
        return scroll
    }

    private fun showSelector() {
        selectorOverlay.visibility = View.VISIBLE
        switchPill.visibility = View.GONE
        loadPublicStores()
    }

    private fun loadPublicStores() {
        storesListContainer.removeAllViews()
        val loadingTv = TextView(this).apply {
            text = "Chargement des restaurants..."
            setTextColor(Color.parseColor("#94A3B8"))
            textSize = 13f
        }
        storesListContainer.addView(loadingTv)

        executor.execute {
            val items = mutableListOf<Triple<String, String, String>>()
            try {
                val conn = (URL("$BASE_API/public/delivery/stores").openConnection() as HttpURLConnection).apply {
                    requestMethod = "GET"
                    connectTimeout = 6000
                    readTimeout = 6000
                }
                if (conn.responseCode == 200) {
                    val raw = conn.inputStream.bufferedReader().readText()
                    val json = JSONObject(raw)
                    val arr = json.optJSONArray("stores")
                    if (arr != null) {
                        for (i in 0 until arr.length()) {
                            val o = arr.getJSONObject(i)
                            val slug = o.optString("slug", o.optString("code", ""))
                            val name = o.optString("name", slug)
                            val city = listOf(o.optString("city", ""), o.optString("phone", ""))
                                .filter { it.isNotBlank() }.joinToString(" · ")
                            if (slug.isNotBlank()) {
                                items.add(Triple(slug, name, city))
                            }
                        }
                    }
                }
                conn.disconnect()
            } catch (_: Exception) {}

            runOnUiThread {
                storesListContainer.removeAllViews()
                if (items.isEmpty()) {
                    val emptyTv = TextView(this).apply {
                        text = "Entrez le code de votre restaurant ci-dessus (ex: taha) pour ouvrir son menu."
                        setTextColor(Color.parseColor("#94A3B8"))
                        textSize = 13f
                    }
                    storesListContainer.addView(emptyTv)
                    return@runOnUiThread
                }
                for ((slug, name, meta) in items) {
                    val card = LinearLayout(this).apply {
                        orientation = LinearLayout.VERTICAL
                        setPadding(36, 30, 36, 30)
                        background = GradientDrawable().apply {
                            setColor(Color.parseColor("#10182B"))
                            cornerRadius = 28f
                            setStroke(2, Color.parseColor("#1E293B"))
                        }
                        layoutParams = LinearLayout.LayoutParams(
                            ViewGroup.LayoutParams.MATCH_PARENT,
                            ViewGroup.LayoutParams.WRAP_CONTENT
                        ).apply { bottomMargin = 20 }
                        setOnClickListener { openRestaurant(slug) }
                    }
                    val tvName = TextView(this).apply {
                        text = "🍴 $name"
                        textSize = 16.5f
                        setTextColor(Color.WHITE)
                    }
                    val tvMeta = TextView(this).apply {
                        text = if (meta.isNotBlank()) "$meta · @$slug" else "@$slug"
                        textSize = 12f
                        setTextColor(Color.parseColor("#34D399"))
                        setPadding(0, 6, 0, 0)
                    }
                    card.addView(tvName)
                    card.addView(tvMeta)
                    storesListContainer.addView(card)
                }
            }
        }
    }

    private fun openRestaurant(slug: String) {
        val clean = slug.trim()
        if (clean.isEmpty()) return
        getSharedPreferences(PREFS, Context.MODE_PRIVATE).edit()
            .putString(KEY_SAVED_SLUG, clean)
            .apply()
        selectorOverlay.visibility = View.GONE
        switchPill.visibility = View.VISIBLE
        webView.loadUrl("$BASE_API/m/${Uri.encode(clean)}?app=1")
    }

    @Deprecated("Deprecated in Java")
    override fun onBackPressed() {
        if (selectorOverlay.visibility != View.VISIBLE && webView.canGoBack()) {
            webView.goBack()
            return
        }
        AlertDialog.Builder(this)
            .setTitle("Full·Tek Livraison")
            .setMessage("Voulez-vous changer de restaurant ou quitter l'application ?")
            .setPositiveButton("Changer de Restaurant") { _, _ -> showSelector() }
            .setNegativeButton("Quitter") { _, _ -> finish() }
            .setNeutralButton("Annuler", null)
            .show()
    }
}
