package app.tabiyomi

import android.app.Activity
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.provider.OpenableColumns
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.FileInputStream
import java.nio.ByteBuffer
import java.util.UUID
import kotlin.concurrent.thread

// Keeps a second copy of the app out of the other app's task
class OpenFileActivity : Activity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val uri = intent?.data
        if (uri != null) {
            startActivity(
                Intent(this, MainActivity::class.java)
                    .setAction(Intent.ACTION_VIEW)
                    .setData(uri)
                    .addFlags(
                        Intent.FLAG_ACTIVITY_NEW_TASK or
                            Intent.FLAG_ACTIVITY_CLEAR_TOP or
                            Intent.FLAG_ACTIVITY_SINGLE_TOP or
                            Intent.FLAG_GRANT_READ_URI_PERMISSION
                    )
            )
        }
        finish()
    }
}

object OpenedFiles {
    private var channel: MethodChannel? = null

    private val waiting = mutableListOf<Map<String, String>>()

    fun connect(
        context: Context,
        messenger: BinaryMessenger,
        pickVideos: (MethodChannel.Result) -> Unit
    ) {
        channel = MethodChannel(messenger, "com.kodjodevf.mangayomi.opened_files").also {
            it.setMethodCallHandler { call, result ->
                if (call.method == "take") {
                    result.success(waiting.toList())
                    waiting.clear()
                } else if (call.method == "pick") {
                    pickVideos(result)
                } else if (call.method == "read") {
                    val uri = Uri.parse(call.argument<String>("address"))
                    val start = call.argument<Number>("start")!!.toLong()
                    val most = call.argument<Int>("most")!!
                    thread {
                        val part = read(context, uri, start, most)
                        Handler(Looper.getMainLooper()).post { result.success(part) }
                    }
                } else {
                    result.notImplemented()
                }
            }
        }
    }

    fun open(activity: Activity, intent: Intent?) {
        if (intent?.action != Intent.ACTION_VIEW) return
        val uri = intent.data ?: return
        // content only: a file path could point at the app's own files
        if (uri.scheme != "content") return
        // Reopening from recents delivers the old intent again
        if (intent.flags and Intent.FLAG_ACTIVITY_LAUNCHED_FROM_HISTORY != 0) return
        val context = activity.applicationContext
        thread {
            val file = if (context.contentResolver.getType(uri)?.startsWith("video/") == true) {
                describe(context, uri)
            } else {
                copy(context, uri)
            }
            activity.runOnUiThread {
                waiting.add(file)
                channel?.invokeMethod("opened", null)
            }
        }
    }

    fun describe(context: Context, uri: Uri): Map<String, String> {
        var name = uri.lastPathSegment ?: "video"
        var size = 0L
        try {
            context.contentResolver.query(
                uri, arrayOf(OpenableColumns.DISPLAY_NAME, OpenableColumns.SIZE), null, null, null
            )?.use { cursor ->
                if (cursor.moveToFirst()) {
                    cursor.getString(0)?.let { name = it }
                    size = cursor.getLong(1)
                }
            }
        } catch (e: Exception) {
        }
        if (File(name).extension.isEmpty()) name = "$name.mp4"
        return mapOf("name" to name, "path" to uri.toString(), "size" to size.toString())
    }

    private fun read(context: Context, uri: Uri, start: Long, most: Int): Map<String, Any>? =
        try {
            context.contentResolver.openFileDescriptor(uri, "r")!!.use { film ->
                if (film.statSize < 0) return null
                val bytes = ByteBuffer.allocate(most)
                FileInputStream(film.fileDescriptor).channel.use {
                    while (bytes.hasRemaining() && it.read(bytes, start + bytes.position()) > 0) {
                    }
                }
                mapOf(
                    "size" to film.statSize,
                    "bytes" to bytes.array().copyOf(bytes.position())
                )
            }
        } catch (e: Exception) {
            null
        }

    private fun copy(context: Context, uri: Uri): Map<String, String> {
        var name = uri.lastPathSegment ?: "file"
        return try {
            context.contentResolver.query(
                uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null
            )?.use { cursor ->
                if (cursor.moveToFirst()) cursor.getString(0)?.let { name = it }
            }
            // The other app picks the name, keep only the last part
            name = File(name).name
            if (name.isBlank() || name == "." || name == "..") name = "file"
            val folder = File(context.cacheDir, "Opened/${UUID.randomUUID()}")
            folder.mkdirs()
            val file = File(folder, name)
            context.contentResolver.openInputStream(uri)!!.use { input ->
                file.outputStream().use { input.copyTo(it) }
            }
            mapOf("name" to name, "path" to file.path)
        } catch (e: Exception) {
            mapOf("name" to name, "error" to (e.message ?: e.toString()))
        }
    }
}
