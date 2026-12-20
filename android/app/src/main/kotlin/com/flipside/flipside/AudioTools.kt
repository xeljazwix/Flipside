package com.flipside.flipside

import android.content.Context
import android.media.AudioFormat
import android.media.AudioManager
import android.media.MediaCodec
import android.media.MediaExtractor
import android.media.MediaFormat
import android.net.ConnectivityManager
import android.os.Build
import android.os.Handler
import android.os.Looper
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.nio.ByteOrder
import java.util.concurrent.Executors
import kotlin.math.log10
import kotlin.math.max
import kotlin.math.roundToInt
import kotlin.math.sqrt

/**
 * Audio helpers for the player (channel `com.flipside/audio`): whether the
 * network is metered, and silence analysis, which decodes the first and last
 * seconds of a track with MediaExtractor + MediaCodec.
 */
class AudioTools(private val context: Context) : MethodChannel.MethodCallHandler {
    private val worker = Executors.newSingleThreadExecutor()
    private val main = Handler(Looper.getMainLooper())

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "isMetered" -> {
                val cm = context.getSystemService(Context.CONNECTIVITY_SERVICE) as ConnectivityManager
                result.success(cm.isActiveNetworkMetered)
            }
            "getVolume" -> {
                val am = context.getSystemService(Context.AUDIO_SERVICE) as AudioManager
                val max = am.getStreamMaxVolume(AudioManager.STREAM_MUSIC).coerceAtLeast(1)
                val min = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                    am.getStreamMinVolume(AudioManager.STREAM_MUSIC)
                } else {
                    0
                }
                val cur = am.getStreamVolume(AudioManager.STREAM_MUSIC)
                result.success(mapOf("value" to cur, "min" to min, "max" to max))
            }
            "setVolume" -> {
                val ratio = (call.argument<Number>("ratio")?.toDouble() ?: 0.5).coerceIn(0.0, 1.0)
                val am = context.getSystemService(Context.AUDIO_SERVICE) as AudioManager
                val max = am.getStreamMaxVolume(AudioManager.STREAM_MUSIC).coerceAtLeast(1)
                val min = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                    am.getStreamMinVolume(AudioManager.STREAM_MUSIC)
                } else {
                    0
                }
                val target = (min + ratio * (max - min)).roundToInt().coerceIn(min, max)
                // Flags 0 avoids popping up Android's system volume panel over Flipside's own bar.
                am.setStreamVolume(AudioManager.STREAM_MUSIC, target, 0)
                result.success(target)
            }
            "analyzeSilence" -> {
                val url = call.argument<String>("url")
                val durationMs = call.argument<Number>("durationMs")?.toLong() ?: 0L
                @Suppress("UNCHECKED_CAST")
                val headers = (call.argument<Map<String, String>>("headers") ?: emptyMap())
                if (url == null || durationMs <= 0) {
                    result.success(null)
                    return
                }
                worker.execute {
                    val bounds = try {
                        analyze(url, headers, durationMs)
                    } catch (e: Throwable) {
                        null
                    }
                    main.post { result.success(bounds) }
                }
            }
            else -> result.notImplemented()
        }
    }

    private class Window(val timeMs: Long, val db: Double)

    private fun analyze(url: String, headers: Map<String, String>, durationMs: Long): Map<String, Long>? {
        val headSpan = minOf(12_000L, durationMs / 3)
        val tailSpan = minOf(20_000L, durationMs / 3)
        val head = measure(url, headers, 0L, headSpan) ?: return null
        val tail = measure(url, headers, max(0L, durationMs - tailSpan), tailSpan) ?: return null

        val start = head.firstOrNull { it.db > SOUND_DB }?.timeMs ?: 0L
        val lastLoud = tail.lastOrNull { it.db > SOUND_DB }
        val end = if (lastLoud == null) durationMs else minOf(durationMs, lastLoud.timeMs + WINDOW_MS)
        return mapOf("start" to start, "end" to end)
    }

    private fun measure(url: String, headers: Map<String, String>, fromMs: Long, spanMs: Long): List<Window>? {
        val extractor = MediaExtractor()
        var codec: MediaCodec? = null
        try {
            if (url.startsWith("file://")) {
                extractor.setDataSource(url.removePrefix("file://"))
            } else {
                extractor.setDataSource(url, headers)
            }
            var track = -1
            for (i in 0 until extractor.trackCount) {
                val mime = extractor.getTrackFormat(i).getString(MediaFormat.KEY_MIME) ?: continue
                if (mime.startsWith("audio/")) {
                    track = i
                    break
                }
            }
            if (track < 0) return null
            extractor.selectTrack(track)
            val format = extractor.getTrackFormat(track)
            val mime = format.getString(MediaFormat.KEY_MIME)!!
            codec = MediaCodec.createDecoderByType(mime)
            codec.configure(format, null, null, 0)
            codec.start()

            val fromUs = fromMs * 1000
            val toUs = (fromMs + spanMs) * 1000
            extractor.seekTo(fromUs, MediaExtractor.SEEK_TO_PREVIOUS_SYNC)

            var channels = format.getIntegerOrNull(MediaFormat.KEY_CHANNEL_COUNT) ?: 2
            var sampleRate = format.getIntegerOrNull(MediaFormat.KEY_SAMPLE_RATE) ?: 48_000
            var floatPcm = false

            val windows = ArrayList<Window>()
            var winStartMs = -1L
            var winSum = 0.0
            var winCount = 0L
            var inputDone = false
            val info = MediaCodec.BufferInfo()
            var idle = 0

            fun flushWindow() {
                if (winCount > 0 && winStartMs >= 0) {
                    val rms = sqrt(winSum / winCount)
                    val db = if (rms <= 1e-9) -120.0 else 20 * log10(rms)
                    windows.add(Window(winStartMs, db))
                }
                winSum = 0.0
                winCount = 0
            }

            while (true) {
                if (!inputDone) {
                    val inIdx = codec.dequeueInputBuffer(10_000)
                    if (inIdx >= 0) {
                        val buf = codec.getInputBuffer(inIdx)!!
                        val size = extractor.readSampleData(buf, 0)
                        val t = extractor.sampleTime
                        if (size < 0 || t > toUs) {
                            codec.queueInputBuffer(inIdx, 0, 0, 0, MediaCodec.BUFFER_FLAG_END_OF_STREAM)
                            inputDone = true
                        } else {
                            codec.queueInputBuffer(inIdx, 0, size, t, 0)
                            extractor.advance()
                        }
                    }
                }
                val outIdx = codec.dequeueOutputBuffer(info, 10_000)
                when {
                    outIdx >= 0 -> {
                        idle = 0
                        val out = codec.getOutputBuffer(outIdx)!!
                        out.position(info.offset)
                        out.limit(info.offset + info.size)
                        out.order(ByteOrder.nativeOrder())
                        val safeChannels = channels.coerceAtLeast(1)
                        val bytesPerSample = if (floatPcm) 4 else 2
                        val frameBytes = bytesPerSample * safeChannels
                        val frames = if (info.size > 0 && out.remaining() >= frameBytes) {
                            minOf(info.size, out.remaining()) / frameBytes
                        } else {
                            0
                        }
                        val tUs = info.presentationTimeUs
                        val frameUs = 1_000_000.0 / sampleRate.coerceAtLeast(8_000)
                        for (f in 0 until frames) {
                            var peak = 0.0
                            for (c in 0 until safeChannels) {
                                val v = if (floatPcm) out.float.toDouble() else out.short / 32768.0
                                peak += v * v
                            }
                            val frameTimeUs = tUs + (f * frameUs).toLong()
                            if (frameTimeUs >= fromUs && frameTimeUs <= toUs) {
                                val ms = frameTimeUs / 1000
                                val bucket = ms - (ms % WINDOW_MS)
                                if (bucket != winStartMs) {
                                    flushWindow()
                                    winStartMs = bucket
                                }
                                winSum += peak / safeChannels
                                winCount++
                            }
                        }
                        codec.releaseOutputBuffer(outIdx, false)
                        if (info.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM != 0) break
                    }
                    outIdx == MediaCodec.INFO_OUTPUT_FORMAT_CHANGED -> {
                        val f = codec.outputFormat
                        channels = (f.getIntegerOrNull(MediaFormat.KEY_CHANNEL_COUNT) ?: channels).coerceAtLeast(1)
                        sampleRate = (f.getIntegerOrNull(MediaFormat.KEY_SAMPLE_RATE) ?: sampleRate).coerceAtLeast(8_000)
                        floatPcm = (f.getIntegerOrNull(MediaFormat.KEY_PCM_ENCODING)
                            ?: AudioFormat.ENCODING_PCM_16BIT) == AudioFormat.ENCODING_PCM_FLOAT
                    }
                    else -> if (inputDone && ++idle > 50) break
                }
            }
            flushWindow()
            return windows
        } catch (_: Throwable) {
            return null
        } finally {
            try { codec?.stop() } catch (_: Throwable) {}
            try { codec?.release() } catch (_: Throwable) {}
            try { extractor.release() } catch (_: Throwable) {}
        }
    }

    private fun MediaFormat.getIntegerOrNull(key: String): Int? =
        if (containsKey(key)) getInteger(key) else null

    companion object {
        const val WINDOW_MS = 100L

        const val SOUND_DB = -50.0
    }
}
