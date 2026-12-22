package love.graceconnect

import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.os.PowerManager
import android.provider.Settings
import android.view.WindowManager
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.android.FlutterActivity
import io.flutter.plugin.common.MethodChannel
import java.security.MessageDigest

class MainActivity : FlutterActivity() {
    private var playBilling: GracePlayBilling? = null
    private var videoExporter: GraceVideoExporter? = null
    private val configChannel = "love.graceconnect/config"
    private var widgetReady = false
    private var widgetChannel: MethodChannel? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        widgetReady = false
        widgetChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "love.graceconnect/home_widget").also { channel ->
            channel.setMethodCallHandler { call, result ->
                when (call.method) {
                    "pinShortcuts", "requestPin", "requestQuotePin" -> {
                        // A launcher may reject pinning even after reporting support.
                        val accepted = try {
                            when (call.method) {
                                "pinShortcuts" -> GraceShortcuts.pin(this)
                                "requestQuotePin" -> DailyWordWidget.requestPin(this)
                                else -> DailyGraceWidget.requestPin(this)
                            }
                        } catch (_: RuntimeException) { false }
                        result.success(accepted)
                    }
                    "style" -> {
                        getSharedPreferences("studio", 0).edit()
                            .putInt("skin", call.argument<Int>("skin") ?: 0)
                            .putFloat("scale", call.argument<Double>("scale")?.toFloat() ?: 1f).apply()
                        DailyGraceWidget.updateAll(this)
                        DailyWordWidget.renderAll(this)
                        val manager = android.appwidget.AppWidgetManager.getInstance(this)
                        GraceShortcuts().onUpdate(this, manager, manager.getAppWidgetIds(
                            android.content.ComponentName(this, GraceShortcuts::class.java)))
                        result.success(null)
                    }
                    "lockWallpaper" -> {
                        val bytes = call.arguments as? ByteArray
                        Thread {
                            val ok = try {
                                val wm = android.app.WallpaperManager.getInstance(applicationContext)
                                android.os.Build.VERSION.SDK_INT >= 24 && bytes != null &&
                                    wm.isWallpaperSupported && wm.isSetWallpaperAllowed &&
                                    bytes.inputStream().use {
                                        wm.setStream(it, null, false, android.app.WallpaperManager.FLAG_LOCK) > 0
                                    }
                            } catch (_: Exception) { false }
                            runOnUiThread { result.success(ok) }
                        }.start()
                    }
                    "configureQuoteWidget" -> {
                        try {
                            DailyWordWidget.configure(this, call.argument<String>("apiUrl").orEmpty(),
                                call.argument<String>("apiKey").orEmpty(), call.argument<String>("viewerId").orEmpty())
                            result.success(null)
                        } catch (_: Exception) { result.error("widget_config", "Unable to configure Daily Word widget", null) }
                    }
                    "quoteViewer" -> { DailyWordWidget.setViewer(this, call.argument<String>("viewerId").orEmpty()); result.success(null) }
                    "quoteEngagement" -> {
                        DailyWordWidget.setEngagement(this, call.argument<String>("id").orEmpty(),
                            (call.argument<Number>("count")?.toLong() ?: 0), call.argument<Boolean>("liked") == true)
                        result.success(null)
                    }
                    "initialDestination" -> {
                        widgetReady = true
                        result.success(takeWidgetDestination(intent))
                    }
                    else -> result.notImplemented()
                }
            }
        }
        videoExporter = GraceVideoExporter(this)
        val playBillingChannel = MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "love.graceconnect/play_billing"
        )
        playBilling = GracePlayBilling(this, playBillingChannel)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "love.graceconnect/media_export")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "watermark" -> videoExporter!!.export(call.argument<String>("input"), result)
                    "cancel" -> { videoExporter?.cancel(); result.success(null) }
                    else -> result.notImplemented()
                }
            }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, configChannel)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "isAndroidMapsApiKeyPresent" -> result.success(isAndroidMapsApiKeyPresent())
                    "getAndroidMapsConfigStatus" -> result.success(androidMapsConfigStatus())
                    "getAndroidMapsApiKey" -> result.success(androidMapsApiKey())
                    "isIgnoringBatteryOptimizations" -> result.success(isIgnoringBatteryOptimizations())
                    "openBatteryOptimizationSettings" -> {
                        openBatteryOptimizationSettings()
                        result.success(null)
                    }
                    "setSecureScreen" -> {
                        val enabled = call.argument<Boolean>("enabled") ?: false
                        setSecureScreen(enabled)
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }

    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        if (widgetReady) takeWidgetDestination(intent)?.let { widgetChannel?.invokeMethod("open", it) }
    }

    override fun onResume() {
        super.onResume()
        DailyGraceWidget.updateAll(this)
        DailyWordWidget.refresh(this)
    }

    private fun takeWidgetDestination(intent: Intent?): Map<String, String>? {
        if (intent == null || (intent.action != DailyGraceWidget.ACTION && intent.action != GraceShortcuts.ACTION)) return null
        val destination = intent.getStringExtra(DailyGraceWidget.EXTRA_DESTINATION) ?: return null
        intent.removeExtra(DailyGraceWidget.EXTRA_DESTINATION)
        if (intent.action == GraceShortcuts.ACTION) {
            return if (destination in setOf("quiz", "bible", "events")) mapOf("destination" to destination) else null
        }
        if (destination !in setOf("scripture", "community", "quote")) return null
        return mapOf("destination" to destination, "reference" to
            intent.getStringExtra(DailyGraceWidget.EXTRA_REFERENCE).orEmpty().take(80),
            "like" to (destination == "quote" && DailyWordWidget.isTrustedLike(this, intent)).toString())
    }

    private fun setSecureScreen(enabled: Boolean) {
        if (enabled) {
            window.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
        } else {
            window.clearFlags(WindowManager.LayoutParams.FLAG_SECURE)
        }
    }

    override fun onDestroy() {
        playBilling?.close()
        videoExporter?.cancel()
        super.onDestroy()
    }

    @Suppress("DEPRECATION")
    private fun isAndroidMapsApiKeyPresent(): Boolean {
        return androidMapsApiKey().isNotEmpty()
    }

    @Suppress("DEPRECATION")
    private fun androidMapsApiKey(): String {
        val appInfo = packageManager.getApplicationInfo(
            packageName,
            PackageManager.GET_META_DATA
        )
        val value = appInfo.metaData
            ?.getString("com.google.android.geo.API_KEY")
            ?.trim()
            .orEmpty()
        return if (value.isNotEmpty() && !value.startsWith("\${")) value else ""
    }

    private fun androidMapsConfigStatus(): Map<String, Any?> {
        return mapOf(
            "hasKey" to isAndroidMapsApiKeyPresent(),
            "packageName" to packageName,
            "signingCertificateSha1" to signingCertificateSha1()
        )
    }

    private fun isIgnoringBatteryOptimizations(): Boolean {
        val powerManager = getSystemService(Context.POWER_SERVICE) as PowerManager
        return powerManager.isIgnoringBatteryOptimizations(packageName)
    }

    private fun openBatteryOptimizationSettings() {
        val intents = listOf(
            Intent(Settings.ACTION_IGNORE_BATTERY_OPTIMIZATION_SETTINGS),
            Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS).apply {
                data = Uri.parse("package:$packageName")
            },
            Intent(Settings.ACTION_SETTINGS)
        )
        for (intent in intents) {
            try {
                intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                startActivity(intent)
                return
            } catch (_: Exception) {
                // Try the next settings panel.
            }
        }
    }

    @Suppress("DEPRECATION")
    private fun signingCertificateSha1(): String {
        return try {
            val signatures = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                packageManager.getPackageInfo(
                    packageName,
                    PackageManager.GET_SIGNING_CERTIFICATES
                ).signingInfo?.apkContentsSigners
            } else {
                packageManager.getPackageInfo(
                    packageName,
                    PackageManager.GET_SIGNATURES
                ).signatures
            }
            val signature = signatures?.firstOrNull() ?: return ""
            val digest = MessageDigest.getInstance("SHA-1")
                .digest(signature.toByteArray())
            digest.joinToString(":") { byte -> "%02X".format(byte) }
        } catch (_: Exception) {
            ""
        }
    }
}
