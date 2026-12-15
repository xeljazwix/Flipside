package com.flipside.flipside

import android.content.ContentProvider
import android.content.ContentValues
import android.database.Cursor
import android.net.Uri
import android.os.ParcelFileDescriptor
import java.io.File
import java.io.FileNotFoundException
import java.net.HttpURLConnection
import java.net.URL
import java.security.MessageDigest

/**
 * Serves artwork to Android Auto. The car's media screen only loads images
 * from content:// URIs, never from the web, so browse items carry
 * content://com.flipside.flipside.carart/a?u=<image address> and this
 * provider downloads the image once into the cache folder and hands the
 * file over.
 *
 * Only https images from the hosts the app's catalogues use are fetched, so
 * other apps cannot use the provider to load arbitrary addresses. The cache
 * is kept under [MAX_BYTES], oldest files first out.
 */
class CarArtProvider : ContentProvider() {
    companion object {
        private const val MAX_BYTES = 60L * 1024 * 1024
        private val HOSTS = listOf(
            "googleusercontent.com", "ggpht.com", "ytimg.com", "gstatic.com",
            "scdn.co", "spotifycdn.com", "mzstatic.com",
        )
    }

    override fun onCreate() = true

    override fun openFile(uri: Uri, mode: String): ParcelFileDescriptor {
        if (mode != "r") throw SecurityException("Read only")
        val address = uri.getQueryParameter("u") ?: throw FileNotFoundException("No image")
        val dir = File(context!!.cacheDir, "car_art").apply { mkdirs() }
        val file = File(dir, sha1(address))
        if (!file.exists() || file.length() == 0L) {
            // The large size first; the original address when that size is missing.
            try {
                download(allowed(address), file)
            } catch (e: FileNotFoundException) {
                val fallback = uri.getQueryParameter("f") ?: throw e
                download(allowed(fallback), file)
            }
            trim(dir)
        } else {
            file.setLastModified(System.currentTimeMillis())
        }
        return ParcelFileDescriptor.open(file, ParcelFileDescriptor.MODE_READ_ONLY)
    }

    private fun allowed(address: String): URL {
        val url = try { URL(address) } catch (e: Exception) { throw FileNotFoundException("Bad image") }
        if (url.protocol != "https" || HOSTS.none { url.host == it || url.host.endsWith(".$it") }) {
            throw FileNotFoundException("Image host not allowed")
        }
        return url
    }

    private fun download(url: URL, file: File) {
        val part = File(file.parentFile, file.name + ".part")
        val conn = url.openConnection() as HttpURLConnection
        try {
            conn.connectTimeout = 8000
            conn.readTimeout = 8000
            conn.setRequestProperty("User-Agent", "Flipside/2.0 (music player app)")
            if (conn.responseCode != 200) throw FileNotFoundException("Image unavailable")
            conn.inputStream.use { input -> part.outputStream().use { input.copyTo(it) } }
            if (!part.renameTo(file)) throw FileNotFoundException("Image not saved")
        } catch (e: Exception) {
            part.delete()
            throw if (e is FileNotFoundException) e else FileNotFoundException("Image download failed")
        } finally {
            conn.disconnect()
        }
    }

    private fun trim(dir: File) {
        val files = dir.listFiles()?.filter { !it.name.endsWith(".part") } ?: return
        var total = files.sumOf { it.length() }
        if (total <= MAX_BYTES) return
        for (f in files.sortedBy { it.lastModified() }) {
            if (total <= MAX_BYTES) break
            total -= f.length()
            f.delete()
        }
    }

    private fun sha1(s: String): String =
        MessageDigest.getInstance("SHA-1").digest(s.toByteArray()).joinToString("") { "%02x".format(it) }

    override fun getType(uri: Uri): String = "image/*"
    override fun query(uri: Uri, p: Array<String>?, s: String?, a: Array<String>?, o: String?): Cursor? = null
    override fun insert(uri: Uri, values: ContentValues?): Uri? = null
    override fun delete(uri: Uri, s: String?, a: Array<String>?) = 0
    override fun update(uri: Uri, v: ContentValues?, s: String?, a: Array<String>?) = 0
}
