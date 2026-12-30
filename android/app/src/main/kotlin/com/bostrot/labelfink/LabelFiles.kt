package com.bostrot.labelfink

import android.app.Activity
import android.content.ActivityNotFoundException
import android.content.Intent
import android.net.Uri
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.IOException
import java.util.concurrent.Executors

/**
 * Saves a file where the user wants it, and takes files that other apps open
 * with this one. Both go through the system, so no permission is needed.
 */
class LabelFiles(private val activity: Activity, private val channel: MethodChannel) :
    MethodChannel.MethodCallHandler {
    private val worker = Executors.newSingleThreadExecutor()
    private var saving: Pair<File, MethodChannel.Result>? = null

    /** Files to open are copied here; Dart deletes each after reading. */
    private val arrived = ArrayDeque<File?>()

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "save" -> save(
                File(call.argument<String>("path")!!),
                call.argument<String>("name")!!,
                call.argument<String>("type")!!,
                result,
            )
            // One after the other; null when there is none.
            "take" -> when {
                arrived.isEmpty() -> result.success(null)
                else -> arrived.removeFirst()?.let { result.success(it.path) }
                    ?: result.error("unreadable", null, null)
            }
            else -> result.notImplemented()
        }
    }

    private fun save(file: File, name: String, type: String, result: MethodChannel.Result) {
        if (saving != null) return result.error("busy", null, null)
        saving = file to result
        val question = Intent(Intent.ACTION_CREATE_DOCUMENT)
            .addCategory(Intent.CATEGORY_OPENABLE)
            .setType(type)
            .putExtra(Intent.EXTRA_TITLE, name)
        try {
            @Suppress("DEPRECATION")
            activity.startActivityForResult(question, REQUEST)
        } catch (_: ActivityNotFoundException) {
            saving = null
            result.error("unsupported", null, null)
        }
    }

    /** Whether this answer was for the question where to save. */
    fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?): Boolean {
        if (requestCode != REQUEST) return false
        val (file, result) = saving ?: return true
        saving = null
        val target = data?.data
        if (resultCode != Activity.RESULT_OK || target == null) {
            result.success(false)
            return true
        }
        worker.execute {
            val done = attempt {
                // "wt": a longer file that was there before leaves no rest.
                activity.contentResolver.openOutputStream(target, "wt")!!.use { out ->
                    file.inputStream().use { it.copyTo(out) }
                }
            }
            activity.runOnUiThread {
                if (done) result.success(true) else result.error("failed", null, null)
            }
        }
        return true
    }

    /** Another app opens a file with this one. */
    fun open(source: Uri) {
        worker.execute {
            val folder = File(activity.cacheDir, "opened").apply { mkdirs() }
            val copy = File.createTempFile("file", null, folder)
            val done = attempt {
                activity.contentResolver.openInputStream(source)!!.use { input ->
                    copy.outputStream().use { input.copyTo(it) }
                }
            }
            if (!done) copy.delete()
            activity.runOnUiThread {
                arrived.addLast(if (done) copy else null)
                channel.invokeMethod("arrived", null)
            }
        }
    }

    /** There was one, but the other app did not let this one read it. */
    fun unreadable() {
        arrived.addLast(null)
        channel.invokeMethod("arrived", null)
    }

    fun close() = worker.shutdown()

    private fun attempt(work: () -> Unit): Boolean = try {
        work()
        true
    } catch (_: IOException) {
        false
    } catch (_: RuntimeException) {
        // The other app may refuse, or be gone.
        false
    }

    companion object {
        const val CHANNEL = "labelfink/files"
        private const val REQUEST = 2102
    }
}
