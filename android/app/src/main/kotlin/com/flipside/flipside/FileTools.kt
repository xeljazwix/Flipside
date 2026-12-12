package com.flipside.flipside

import android.app.Activity
import android.content.Intent
import android.net.Uri
import android.os.Handler
import android.os.Looper
import android.provider.OpenableColumns
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.Executors

/**
 * Saves and opens small text files through the Storage Access Framework
 * (channel `com.flipside/files`), so no storage permission is needed.
 * MainActivity forwards its activity results to [onActivityResult].
 */
class FileTools(private val activity: Activity) : MethodChannel.MethodCallHandler {
    companion object {
        private const val SAVE = 0x4653
        private const val OPEN = 0x4654
        private const val MAX_BYTES = 2 * 1024 * 1024
    }

    private val io = Executors.newSingleThreadExecutor()
    private val main = Handler(Looper.getMainLooper())

    private var pendingSave: Pair<MethodChannel.Result, String>? = null
    private var pendingOpen: MethodChannel.Result? = null

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "saveText" -> {
                val name = call.argument<String>("name") ?: "flipside.json"
                val mime = call.argument<String>("mime") ?: "application/json"
                val text = call.argument<String>("text") ?: ""
                pendingSave?.first?.success(null)
                pendingSave = result to text
                val intent = Intent(Intent.ACTION_CREATE_DOCUMENT).apply {
                    addCategory(Intent.CATEGORY_OPENABLE)
                    type = mime
                    putExtra(Intent.EXTRA_TITLE, name)
                }
                activity.startActivityForResult(intent, SAVE)
            }
            "openText" -> {
                pendingOpen?.success(null)
                pendingOpen = result
                // Any type: .json and .txt files often come without a useful
                // MIME type; the app checks the content itself.
                val intent = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
                    addCategory(Intent.CATEGORY_OPENABLE)
                    type = "*/*"
                }
                activity.startActivityForResult(intent, OPEN)
            }
            else -> result.notImplemented()
        }
    }

    fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?): Boolean {
        when (requestCode) {
            SAVE -> {
                val (result, text) = pendingSave ?: return true
                pendingSave = null
                val uri = data?.data
                if (resultCode != Activity.RESULT_OK || uri == null) {
                    result.success(null)
                    return true
                }
                io.execute {
                    val ok = try {
                        activity.contentResolver.openOutputStream(uri, "wt")?.use {
                            it.write(text.toByteArray(Charsets.UTF_8))
                        } != null
                    } catch (e: Exception) {
                        false
                    }
                    main.post { result.success(ok) }
                }
                return true
            }
            OPEN -> {
                val result = pendingOpen ?: return true
                pendingOpen = null
                val uri = data?.data
                if (resultCode != Activity.RESULT_OK || uri == null) {
                    result.success(null)
                    return true
                }
                io.execute {
                    val read = try {
                        mapOf("name" to displayName(uri), "text" to readText(uri))
                    } catch (e: Exception) {
                        null
                    }
                    main.post {
                        if (read == null) {
                            result.error("read_failed", "Couldn't read the file", null)
                        } else {
                            result.success(read)
                        }
                    }
                }
                return true
            }
        }
        return false
    }

    private fun readText(uri: Uri): String {
        val input = activity.contentResolver.openInputStream(uri)
            ?: throw IllegalStateException("No stream")
        input.use {
            val bytes = it.readBytes()
            if (bytes.size > MAX_BYTES) throw IllegalStateException("Too large")
            return String(bytes, Charsets.UTF_8)
        }
    }

    private fun displayName(uri: Uri): String? {
        activity.contentResolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)
            ?.use { c ->
                if (c.moveToFirst()) return c.getString(0)
            }
        return uri.lastPathSegment
    }
}
