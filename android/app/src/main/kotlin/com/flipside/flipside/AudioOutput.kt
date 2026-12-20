package com.flipside.flipside

import android.content.Context
import android.content.Intent
import android.media.AudioAttributes
import android.media.AudioDeviceCallback
import android.media.AudioDeviceInfo
import android.media.AudioFormat
import android.media.AudioManager
import android.media.AudioMixerAttributes
import android.media.MediaCodecList
import android.media.MediaRouter2
import android.media.Spatializer
import android.media.audiofx.AudioEffect
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.provider.Settings
import android.util.Log
import androidx.annotation.RequiresApi
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.Executor

/**
 * Where the music is playing, plus Android 14+ USB DAC bit-perfect mixer
 * control and native Dolby Atmos / Spatializer capability detection.
 *
 * Streams the current output on `com.flipside/output` (kind, name, every
 * connected output, mixer rate, USB DAC capabilities/state, and Dolby/Spatial
 * support for the active device) whenever a device or spatializer state
 * changes, and handles output actions on `com.flipside/output_actions`.
 */
class AudioOutput(private val context: Context) :
    EventChannel.StreamHandler, MethodChannel.MethodCallHandler {
    private val audio = context.getSystemService(Context.AUDIO_SERVICE) as AudioManager
    private val main = Handler(Looper.getMainLooper())
    private val mainExecutor = Executor { r -> main.post(r) }
    private var sink: EventChannel.EventSink? = null

    private var wantBitPerfect = false
    private var wantMatchRate = true
    private var targetRate: Int? = null
    private var targetBitDepth: Int? = null

    private var spatializerListener: Any? = null

    private val cachedDolbyCodecs: List<String> by lazy { detectDolbyDecoders() }
    private val cachedOemDolby: Boolean by lazy { detectOemDolbyEffect() }

    private val callback = object : AudioDeviceCallback() {
        override fun onAudioDevicesAdded(added: Array<out AudioDeviceInfo>) {
            if (wantBitPerfect && added.any { isUsbAudio(it.type) }) {
                applyUsbMixer()
            }
            send()
        }

        override fun onAudioDevicesRemoved(removed: Array<out AudioDeviceInfo>) = send()
    }

    override fun onListen(arguments: Any?, events: EventChannel.EventSink) {
        sink = events
        audio.registerAudioDeviceCallback(callback, main)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S_V2) {
            registerSpatializerListenerApi32()
        }
        send()
    }

    override fun onCancel(arguments: Any?) {
        audio.unregisterAudioDeviceCallback(callback)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S_V2) {
            unregisterSpatializerListenerApi32()
        }
        sink = null
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "openSwitcher" -> result.success(openSwitcher())
            "openBluetooth" -> result.success(open(Intent(Settings.ACTION_BLUETOOTH_SETTINGS)))
            "openSoundSettings" -> result.success(open(Intent(Settings.ACTION_SOUND_SETTINGS)))
            "usbDacStatus" -> result.success(usbSnapshot())
            "configureUsbDac" -> {
                wantBitPerfect = call.argument<Boolean>("enabled") ?: false
                wantMatchRate = call.argument<Boolean>("matchSampleRate") ?: true
                targetRate = call.argument<Int>("targetSampleRate")
                targetBitDepth = call.argument<Int>("targetBitDepth")
                applyUsbMixer()
                send()
                result.success(usbSnapshot())
            }
            else -> result.notImplemented()
        }
    }

    private fun send() {
        val s = sink ?: return
        try {
            s.success(snapshot())
        } catch (t: Throwable) {
            Log.w(TAG, "AudioOutput snapshot failed", t)
        }
    }

    private fun snapshot(): Map<String, Any?> {
        val rawDevices = audio.getDevices(AudioManager.GET_DEVICES_OUTPUTS)
        val ranked = rawDevices.mapNotNull { d ->
            kind(d.type)?.let { k -> OutputEntry(d, k, name(d, k), rank(k)) }
        }
        val outputs = ranked.distinctBy { it.kind to it.name }
        val current = outputs.maxByOrNull { it.rank }
        val systemRate = audio.getProperty(AudioManager.PROPERTY_OUTPUT_SAMPLE_RATE)?.toIntOrNull()
        return mapOf(
            "kind" to (current?.kind ?: "phone"),
            "name" to current?.name,
            "devices" to outputs.map { mapOf("kind" to it.kind, "name" to it.name) },
            "sdk" to Build.VERSION.SDK_INT,
            "systemSampleRate" to systemRate,
            "usb" to usbSnapshot(rawDevices),
            "dolby" to dolbySnapshot(current?.device),
        )
    }

    private data class OutputEntry(
        val device: AudioDeviceInfo,
        val kind: String,
        val name: String?,
        val rank: Int,
    )

    private fun dolbySnapshot(activeDevice: AudioDeviceInfo?): Map<String, Any?> {
        val passthrough = activeDevice?.encodings
            ?.map(::dolbyEncodingLabel)
            ?.filterNotNull()
            ?.distinct()
            ?: emptyList()
        val decoders = cachedDolbyCodecs
        val oemDolby = cachedOemDolby

        var spatialAvailable = false
        var spatialEnabled = false
        var spatialActiveOnDevice = false
        var headTracking = false

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S_V2) {
            val sp = readSpatializerApi32()
            spatialAvailable = sp.available
            spatialEnabled = sp.enabled
            spatialActiveOnDevice = sp.canSpatialize
            headTracking = sp.headTracking
        }

        // The current output device supports Dolby/Spatial when it exposes
        // Dolby passthrough encodings, Android's Spatializer can spatialize on
        // this device, or the phone ships a Dolby Atmos decoder / OEM Dolby
        // audio engine for the active output.
        val hasAtmosDecoder = decoders.any { it.contains("Atmos") || it.contains("AC-4") }
        val supportedOnDevice = passthrough.isNotEmpty() ||
            spatialActiveOnDevice ||
            oemDolby ||
            (hasAtmosDecoder && activeDevice != null)

        return mapOf(
            "supported" to supportedOnDevice,
            "decoders" to decoders,
            "passthrough" to passthrough,
            "oemDolby" to oemDolby,
            "spatializerAvailable" to spatialAvailable,
            "spatializerEnabled" to spatialEnabled,
            "canSpatialize" to spatialActiveOnDevice,
            "headTracking" to headTracking,
        )
    }

    private data class SpatialState(
        val available: Boolean,
        val enabled: Boolean,
        val canSpatialize: Boolean,
        val headTracking: Boolean,
    )

    @RequiresApi(Build.VERSION_CODES.S_V2)
    private fun readSpatializerApi32(): SpatialState {
        return try {
            val sp = audio.spatializer
            val level = sp.immersiveAudioLevel
            val supported = level != Spatializer.SPATIALIZER_IMMERSIVE_LEVEL_NONE
            val available = supported && sp.isAvailable
            val enabled = available && sp.isEnabled
            val format51 = AudioFormat.Builder()
                .setEncoding(AudioFormat.ENCODING_PCM_16BIT)
                .setSampleRate(48_000)
                .setChannelMask(AudioFormat.CHANNEL_OUT_5POINT1)
                .build()
            val canSpatialize = available && sp.canBeSpatialized(mediaAttributes(), format51)
            val headTracking = available && sp.isHeadTrackerAvailable
            SpatialState(available, enabled, canSpatialize, headTracking)
        } catch (t: Throwable) {
            Log.w(TAG, "readSpatializerApi32 failed", t)
            SpatialState(false, false, false, false)
        }
    }

    @RequiresApi(Build.VERSION_CODES.S_V2)
    private fun registerSpatializerListenerApi32() {
        try {
            val sp = audio.spatializer
            val listener = object : Spatializer.OnSpatializerStateChangedListener {
                override fun onSpatializerEnabledChanged(s: Spatializer, enabled: Boolean) = send()
                override fun onSpatializerAvailableChanged(s: Spatializer, available: Boolean) = send()
            }
            sp.addOnSpatializerStateChangedListener(mainExecutor, listener)
            spatializerListener = listener
        } catch (t: Throwable) {
            Log.w(TAG, "registerSpatializerListenerApi32 failed", t)
        }
    }

    @RequiresApi(Build.VERSION_CODES.S_V2)
    private fun unregisterSpatializerListenerApi32() {
        val listener = spatializerListener as? Spatializer.OnSpatializerStateChangedListener ?: return
        spatializerListener = null
        try {
            audio.spatializer.removeOnSpatializerStateChangedListener(listener)
        } catch (_: Throwable) {
        }
    }

    private fun detectDolbyDecoders(): List<String> {
        val found = LinkedHashSet<String>()
        try {
            val list = MediaCodecList(MediaCodecList.REGULAR_CODECS)
            for (info in list.codecInfos) {
                if (info.isEncoder) continue
                for (type in info.supportedTypes) {
                    when (type.lowercase()) {
                        "audio/eac3-joc" -> found.add("Dolby Atmos (DD+ JOC)")
                        "audio/eac3" -> found.add("Dolby Digital+")
                        "audio/ac3" -> found.add("Dolby Digital")
                        "audio/ac4" -> found.add("Dolby AC-4")
                    }
                }
            }
        } catch (t: Throwable) {
            Log.w(TAG, "detectDolbyDecoders failed", t)
        }
        return found.toList()
    }

    private fun detectOemDolbyEffect(): Boolean {
        return try {
            val effects = AudioEffect.queryEffects() ?: return false
            effects.any { fx ->
                val text = "${fx.name} ${fx.implementor}".lowercase()
                text.contains("dolby") || text.contains("atmos")
            }
        } catch (_: Throwable) {
            false
        }
    }

    private fun dolbyEncodingLabel(encoding: Int): String? = when (encoding) {
        AudioFormat.ENCODING_E_AC3_JOC -> "Dolby Atmos"
        AudioFormat.ENCODING_E_AC3 -> "Dolby Digital+"
        AudioFormat.ENCODING_AC3 -> "Dolby Digital"
        AudioFormat.ENCODING_AC4 -> "Dolby AC-4"
        AudioFormat.ENCODING_DOLBY_TRUEHD -> "Dolby TrueHD"
        else -> null
    }

    private fun usbSnapshot(
        rawDevices: Array<AudioDeviceInfo> = audio.getDevices(AudioManager.GET_DEVICES_OUTPUTS),
    ): Map<String, Any?>? {
        val usb = rawDevices.firstOrNull { isUsbAudio(it.type) } ?: return null
        val rates = usb.sampleRates.filter { it > 0 }.distinct().sorted()
        val encodings = usb.encodings.map(::encodingLabel).filterNotNull().distinct()
        var bpSupported = false
        var bpActive = false
        var mixerRate: Int? = null
        var mixerEncoding: String? = null

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
            val info = readUsbMixerApi34(usb)
            bpSupported = info.supported
            bpActive = info.active
            mixerRate = info.sampleRate
            mixerEncoding = info.encoding
        }

        return mapOf(
            "name" to (name(usb, "usb") ?: "USB Audio"),
            "sampleRates" to rates,
            "encodings" to encodings,
            "bitPerfectSupported" to bpSupported,
            "bitPerfectActive" to bpActive,
            "mixerSampleRate" to mixerRate,
            "mixerEncoding" to mixerEncoding,
        )
    }

    private data class MixerState(
        val supported: Boolean,
        val active: Boolean,
        val sampleRate: Int?,
        val encoding: String?,
    )

    private fun mediaAttributes(): AudioAttributes = AudioAttributes.Builder()
        .setUsage(AudioAttributes.USAGE_MEDIA)
        .setContentType(AudioAttributes.CONTENT_TYPE_MUSIC)
        .build()

    private fun applyUsbMixer() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.UPSIDE_DOWN_CAKE) return
        applyUsbMixerApi34()
    }

    @RequiresApi(Build.VERSION_CODES.UPSIDE_DOWN_CAKE)
    private fun readUsbMixerApi34(usb: AudioDeviceInfo): MixerState {
        return try {
            val supported = audio.getSupportedMixerAttributes(usb)
                .any { it.mixerBehavior == AudioMixerAttributes.MIXER_BEHAVIOR_BIT_PERFECT }
            val pref = audio.getPreferredMixerAttributes(mediaAttributes(), usb)
            val active = pref != null &&
                pref.mixerBehavior == AudioMixerAttributes.MIXER_BEHAVIOR_BIT_PERFECT
            val fmt = pref?.format
            MixerState(
                supported = supported,
                active = active,
                sampleRate = fmt?.sampleRate?.takeIf { it > 0 },
                encoding = fmt?.encoding?.let(::encodingLabel),
            )
        } catch (e: Exception) {
            Log.w(TAG, "readUsbMixerApi34 failed", e)
            MixerState(false, false, null, null)
        }
    }

    @RequiresApi(Build.VERSION_CODES.UPSIDE_DOWN_CAKE)
    private fun applyUsbMixerApi34() {
        val usb = audio.getDevices(AudioManager.GET_DEVICES_OUTPUTS)
            .firstOrNull { isUsbAudio(it.type) } ?: return
        val attrs = mediaAttributes()
        try {
            if (!wantBitPerfect) {
                audio.clearPreferredMixerAttributes(attrs, usb)
                return
            }
            val candidates = audio.getSupportedMixerAttributes(usb)
                .filter { it.mixerBehavior == AudioMixerAttributes.MIXER_BEHAVIOR_BIT_PERFECT }
            if (candidates.isEmpty()) return
            val picked = pickBitPerfect(candidates) ?: return
            audio.setPreferredMixerAttributes(attrs, usb, picked)
        } catch (e: Exception) {
            Log.w(TAG, "applyUsbMixerApi34 failed", e)
        }
    }

    @RequiresApi(Build.VERSION_CODES.UPSIDE_DOWN_CAKE)
    private fun pickBitPerfect(candidates: List<AudioMixerAttributes>): AudioMixerAttributes? {
        val desiredRate = if (wantMatchRate) targetRate else null
        val desiredBits = targetBitDepth ?: 16

        return candidates.maxWithOrNull(
            compareBy<AudioMixerAttributes>(
                { c ->
                    val r = c.format.sampleRate
                    if (desiredRate == null || desiredRate <= 0) {
                        r
                    } else when {
                        r == desiredRate -> 1_000_000_000
                        r > desiredRate && r % desiredRate == 0 -> 900_000_000 - r
                        r > desiredRate -> 800_000_000 - (r - desiredRate)
                        else -> r
                    }
                },
                { c ->
                    val bits = encodingBits(c.format.encoding)
                    when {
                        bits == desiredBits -> 100
                        bits > desiredBits -> 80 - (bits - desiredBits)
                        else -> bits
                    }
                },
                { c -> if (c.format.channelCount == 2) 1 else 0 },
            ),
        )
    }

    private fun isUsbAudio(type: Int): Boolean =
        type == AudioDeviceInfo.TYPE_USB_DEVICE ||
            type == AudioDeviceInfo.TYPE_USB_HEADSET ||
            type == AudioDeviceInfo.TYPE_USB_ACCESSORY

    private fun encodingBits(encoding: Int): Int = when (encoding) {
        AudioFormat.ENCODING_PCM_16BIT -> 16
        AudioFormat.ENCODING_PCM_24BIT_PACKED -> 24
        AudioFormat.ENCODING_PCM_32BIT -> 32
        AudioFormat.ENCODING_PCM_FLOAT -> 32
        else -> 0
    }

    private fun encodingLabel(encoding: Int): String? = when (encoding) {
        AudioFormat.ENCODING_PCM_16BIT -> "16-bit PCM"
        AudioFormat.ENCODING_PCM_24BIT_PACKED -> "24-bit PCM"
        AudioFormat.ENCODING_PCM_32BIT -> "32-bit PCM"
        AudioFormat.ENCODING_PCM_FLOAT -> "32-bit Float"
        else -> null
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

    private companion object {
        const val TAG = "AudioOutput"
    }
}
