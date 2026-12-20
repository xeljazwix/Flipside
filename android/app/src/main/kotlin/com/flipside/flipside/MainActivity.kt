package com.flipside.flipside

import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import android.view.RoundedCorner
import android.webkit.CookieManager
import com.ryanheise.audioservice.AudioServiceActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel

// audio_service needs its own Activity base class: it shares one cached
// FlutterEngine between the UI and the background playback service. With a
// plain FlutterActivity, AudioService.init fails and there is no media
// notification / lock-screen / headset control.
class MainActivity : AudioServiceActivity() {
    private val channelName = "com.flipside/auth"
    private var files: FileTools? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, channelName).setMethodCallHandler { call, result ->
            when (call.method) {
                // Reads the WebView cookie jar for a URL, including HttpOnly
                // cookies that page JavaScript cannot see. Used by the login
                // screens to capture YouTube Music and Spotify sessions.
                "getCookies" -> {
                    val url = call.argument<String>("url") ?: "https://music.youtube.com"
                    val cookieManager = CookieManager.getInstance()
                    cookieManager.setAcceptCookie(true)
                    cookieManager.flush()
                    result.success(cookieManager.getCookie(url) ?: "")
                }
                "clearCookies" -> {
                    val cookieManager = CookieManager.getInstance()
                    cookieManager.removeAllCookies { _ ->
                        cookieManager.flush()
                        result.success(true)
                    }
                }
                else -> result.notImplemented()
            }
        }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "com.flipside/audio")
            .setMethodCallHandler(AudioTools(applicationContext))
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "com.flipside/fx")
            .setMethodCallHandler(AudioFx())
        EventChannel(flutterEngine.dartExecutor.binaryMessenger, "com.flipside/volume")
            .setStreamHandler(VolumeWatcher(applicationContext))
        val output = AudioOutput(applicationContext)
        EventChannel(flutterEngine.dartExecutor.binaryMessenger, "com.flipside/output")
            .setStreamHandler(output)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "com.flipside/output_actions")
            .setMethodCallHandler(output)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "com.flipside/icon")
            .setMethodCallHandler(AppIcons(applicationContext))
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "com.flipside/display")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "cornerRadius" -> result.success(screenCornerRadiusDp())
                    "highRefresh" -> {
                        setHighRefresh(call.arguments as? Boolean ?: false)
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "com.flipside/app")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "info" -> result.success(appInfo())
                    else -> result.notImplemented()
                }
            }
        val fileTools = FileTools(this)
        files = fileTools
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "com.flipside/files")
            .setMethodCallHandler(fileTools)
    }

    // Asks for the display mode with the highest refresh rate at the current
    // resolution, or (off) gives the choice back to the system. Android may
    // still lower it, for example in battery saver.
    private fun setHighRefresh(on: Boolean) {
        val display = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            display
        } else {
            @Suppress("DEPRECATION")
            windowManager.defaultDisplay
        } ?: return
        val current = display.mode
        val best = display.supportedModes
            .filter { it.physicalWidth == current.physicalWidth && it.physicalHeight == current.physicalHeight }
            .maxByOrNull { it.refreshRate }
        val params = window.attributes
        params.preferredDisplayModeId = if (on && best != null) best.modeId else 0
        params.preferredRefreshRate = if (on && best != null) best.refreshRate else 0f
        window.attributes = params
    }

    // App version and phone details for the About page and bug reports.
    private fun appInfo(): Map<String, Any> {
        val pkg = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            packageManager.getPackageInfo(packageName, PackageManager.PackageInfoFlags.of(0))
        } else {
            @Suppress("DEPRECATION")
            packageManager.getPackageInfo(packageName, 0)
        }
        val build = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            pkg.longVersionCode
        } else {
            @Suppress("DEPRECATION")
            pkg.versionCode.toLong()
        }
        return mapOf(
            "version" to (pkg.versionName ?: "?"),
            "build" to build.toString(),
            "manufacturer" to Build.MANUFACTURER,
            "model" to Build.MODEL,
            "android" to Build.VERSION.RELEASE,
            "sdk" to Build.VERSION.SDK_INT,
        )
    }

    private fun screenCornerRadiusDp(): Double {
        val density = resources.displayMetrics.density
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            val corner = window.decorView.rootWindowInsets
                ?.getRoundedCorner(RoundedCorner.POSITION_TOP_LEFT)
            if (corner != null && corner.radius > 0) return corner.radius / density.toDouble()
        }
        // Older Android / OEMs that do not report it: the framework dimen.
        @Suppress("DiscouragedApi")
        val id = resources.getIdentifier("rounded_corner_radius_top", "dimen", "android")
        if (id != 0) {
            val px = resources.getDimensionPixelSize(id)
            if (px > 0) return px / density.toDouble()
        }
        return 0.0
    }

    @Deprecated("Activity results still arrive here for startActivityForResult")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (files?.onActivityResult(requestCode, resultCode, data) == true) return
        @Suppress("DEPRECATION")
        super.onActivityResult(requestCode, resultCode, data)
    }

    override fun onStop() {
        super.onStop()
        // A new launcher icon is switched in once the app is in the
        // background, where the launcher refreshing it cannot close it.
        AppIcons.applyPending(applicationContext)
    }
}
