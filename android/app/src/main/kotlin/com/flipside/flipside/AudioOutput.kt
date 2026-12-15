package com.flipside.flipside

import android.content.Context
import android.content.Intent
import android.media.AudioDeviceCallback
import android.media.AudioDeviceInfo
import android.media.AudioManager
import android.media.MediaRouter2
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.provider.Settings
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/**
 * Where the music is playing. Streams the current output on
 * `com.flipside/output` (kind, name, and every connected output) whenever a
 * device connects or disconnects, and opens the system's own output picker
 * or Bluetooth settings on `com.flipside/output_actions`.
 *
 * Android has no public "current media route" for apps, so the output is
 * the one media would go to by Android's own preference: Bluetooth, then
 * wired and USB, then HDMI, then the phone's speaker.
 */
class AudioOutput(private val context: Context) :
    EventChannel.StreamHandler, MethodChannel.MethodCallHandler {
    private val audio = context.getSystemService(Context.AUDIO_SERVICE) as AudioManager
    private val main = Handler(Looper.getMainLooper())
    private var sink: EventChannel.EventSink? = null

    private val callback = object : AudioDeviceCallback() {
        override fun onAudioDevicesAdded(added: Array<out AudioDeviceInfo>) = send()
        override fun onAudioDevicesRemoved(removed: Array<out AudioDeviceInfo>) = send()
    }

    override fun onListen(arguments: Any?, events: EventChannel.EventSink) {
        sink = events
        audio.registerAudioDeviceCallback(callback, main)
        send()
    }

    override fun onCancel(arguments: Any?) {
        audio.unregisterAudioDeviceCallback(callback)
        sink = null
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "openSwitcher" -> result.success(openSwitcher())
            "openBluetooth" -> result.success(open(Intent(Settings.ACTION_BLUETOOTH_SETTINGS)))
            else -> result.notImplemented()
        }
    }

    private fun send() {
        sink?.success(snapshot())
    }

    private fun snapshot(): Map<String, Any?> {
        val outputs = audio.getDevices(AudioManager.GET_DEVICES_OUTPUTS)
            .mapNotNull { d -> kind(d.type)?.let { Triple(it, name(d, it), rank(it)) } }
            .distinctBy { it.first to it.second }
        val current = outputs.maxByOrNull { it.third }
        return mapOf(
            "kind" to (current?.first ?: "phone"),
            "name" to current?.second,
            "devices" to outputs.map { mapOf("kind" to it.first, "name" to it.second) },
        )
    }

    private fun kind(type: Int): String? = when (type) {
        AudioDeviceInfo.TYPE_BLUETOOTH_A2DP,
        AudioDeviceInfo.TYPE_BLE_HEADSET,
        AudioDeviceInfo.TYPE_BLE_SPEAKER,
        AudioDeviceInfo.TYPE_BLE_BROADCAST,
        AudioDeviceInfo.TYPE_HEARING_AID -> "bluetooth"
        AudioDeviceInfo.TYPE_WIRED_HEADSET,
        AudioDeviceInfo.TYPE_WIRED_HEADPHONES,
        AudioDeviceInfo.TYPE_LINE_ANALOG,
        AudioDeviceInfo.TYPE_LINE_DIGITAL,
        AudioDeviceInfo.TYPE_AUX_LINE -> "wired"
        AudioDeviceInfo.TYPE_USB_HEADSET,
        AudioDeviceInfo.TYPE_USB_DEVICE,
        AudioDeviceInfo.TYPE_USB_ACCESSORY,
        AudioDeviceInfo.TYPE_DOCK -> "usb"
        AudioDeviceInfo.TYPE_HDMI,
        AudioDeviceInfo.TYPE_HDMI_ARC,
        AudioDeviceInfo.TYPE_HDMI_EARC -> "hdmi"
        AudioDeviceInfo.TYPE_BUILTIN_SPEAKER -> "phone"
        else -> null
    }

    private fun rank(kind: String) = when (kind) {
        "bluetooth" -> 4
        "wired", "usb" -> 3
        "hdmi" -> 2
        else -> 1
    }

    /** The device's own name, unless it is just the phone's model name. */
    private fun name(d: AudioDeviceInfo, kind: String): String? {
        if (kind == "phone") return null
        val n = d.productName?.toString()?.trim()
        return if (n.isNullOrEmpty() || n == Build.MODEL) null else n
    }

    /** The system's media output picker: Android 14+ has an API, 11 to 13 a SystemUI broadcast. */
    private fun openSwitcher(): Boolean {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
            return try {
                MediaRouter2.getInstance(context).showSystemOutputSwitcher()
            } catch (e: Exception) {
                false
            }
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            return try {
                context.sendBroadcast(
                    Intent("com.android.systemui.action.LAUNCH_MEDIA_OUTPUT_DIALOG")
                        .setPackage("com.android.systemui")
                        .putExtra("package_name", context.packageName),
                )
                true
            } catch (e: Exception) {
                false
            }
        }
        return false
    }

    private fun open(intent: Intent): Boolean = try {
        context.startActivity(intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
        true
    } catch (e: Exception) {
        false
    }
}
