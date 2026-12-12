package com.flipside.flipside

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.media.AudioManager
import android.os.Build
import io.flutter.plugin.common.EventChannel

/**
 * Streams the media volume (channel `com.flipside/volume`) so the player can
 * pause when it is turned all the way down. Android announces changes with the
 * `VOLUME_CHANGED_ACTION` broadcast; the value is read from AudioManager.
 */
class VolumeWatcher(private val context: Context) : EventChannel.StreamHandler {
    private val audio = context.getSystemService(Context.AUDIO_SERVICE) as AudioManager
    private var receiver: BroadcastReceiver? = null
    private var last = -1

    override fun onListen(arguments: Any?, events: EventChannel.EventSink) {
        last = audio.getStreamVolume(AudioManager.STREAM_MUSIC)
        events.success(last)
        val r = object : BroadcastReceiver() {
            override fun onReceive(c: Context, intent: Intent) {
                val v = audio.getStreamVolume(AudioManager.STREAM_MUSIC)
                if (v == last) return
                last = v
                events.success(v)
            }
        }
        val filter = IntentFilter("android.media.VOLUME_CHANGED_ACTION")
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            context.registerReceiver(r, filter, Context.RECEIVER_EXPORTED)
        } else {
            context.registerReceiver(r, filter)
        }
        receiver = r
    }

    override fun onCancel(arguments: Any?) {
        receiver?.let {
            try {
                context.unregisterReceiver(it)
            } catch (_: IllegalArgumentException) {
            }
        }
        receiver = null
    }
}
