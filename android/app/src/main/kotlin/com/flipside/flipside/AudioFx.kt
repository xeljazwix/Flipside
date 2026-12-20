package com.flipside.flipside

import android.media.audiofx.DynamicsProcessing
import android.os.Build
import android.util.Log
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/**
 * Equalizer, bass, stereo width and gain through DynamicsProcessing (Android 9+),
 * one chain per player deck. Dart computes the band gains; this class only
 * applies them, with a limiter last so boosts never clip.
 */
class AudioFx : MethodChannel.MethodCallHandler {
    private class Chain(val session: Int, val bands: Int, val fx: DynamicsProcessing)

    private val chains = HashMap<Int, Chain>()

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "supported" -> result.success(Build.VERSION.SDK_INT >= Build.VERSION_CODES.P)
            "apply" -> result.success(apply(call))
            "release" -> {
                release(call.argument<Int>("deck") ?: -1)
                result.success(null)
            }
            else -> result.notImplemented()
        }
    }

    private fun apply(call: MethodCall): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.P) return false
        val deck = call.argument<Int>("deck") ?: return false
        val session = call.argument<Int>("session") ?: return false
        val cutoffs = call.argument<List<Double>>("cutoffs") ?: return false
        val left = call.argument<List<Double>>("left") ?: return false
        val right = call.argument<List<Double>>("right") ?: return false
        val gain = (call.argument<Double>("gain") ?: 0.0).toFloat()
        if (session <= 0 || cutoffs.isEmpty() || left.size != cutoffs.size || right.size != cutoffs.size) return false
        return try {
            var chain = chains[deck]
            if (chain == null || chain.session != session || chain.bands != cutoffs.size) {
                release(deck)
                chain = Chain(session, cutoffs.size, create(session, cutoffs.size))
                chains[deck] = chain
            }
            val fx = chain.fx
            for (channel in 0 until CHANNELS) {
                val gains = if (channel == 0) left else right
                for (i in cutoffs.indices) {
                    fx.setPreEqBandByChannelIndex(
                        channel,
                        i,
                        DynamicsProcessing.EqBand(true, cutoffs[i].toFloat(), gains[i].toFloat()),
                    )
                }
                fx.setInputGainbyChannel(channel, gain)
            }
            fx.enabled = true
            true
        } catch (t: Throwable) {
            Log.w(TAG, "could not apply effects to session $session", t)
            release(deck)
            false
        }
    }

    private fun create(session: Int, bands: Int): DynamicsProcessing {
        val config = DynamicsProcessing.Config.Builder(
            DynamicsProcessing.VARIANT_FAVOR_FREQUENCY_RESOLUTION,
            CHANNELS,
            true, bands,
            false, 0,
            false, 0,
            true,
        ).build()
        // Catches what the EQ and the gain push over full scale.
        config.setLimiterAllChannelsTo(
            DynamicsProcessing.Limiter(true, true, 0, 1f, 60f, 10f, -1f, 0f),
        )
        return DynamicsProcessing(0, session, config)
    }

    private fun release(deck: Int) {
        val chain = chains.remove(deck) ?: return
        try {
            chain.fx.enabled = false
            chain.fx.release()
        } catch (_: Throwable) {
        }
    }

    private companion object {
        const val TAG = "AudioFx"
        const val CHANNELS = 2
    }
}
