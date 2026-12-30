package com.bostrot.labelfink

import android.app.Activity
import android.content.Intent
import android.os.Bundle

/**
 * Takes a file from another app and hands it to the one [MainActivity]. Were
 * that opened directly, a second one would start inside the other app, and two
 * would write to the same labels.
 */
class OpenFileActivity : Activity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        intent?.data?.let { file ->
            try {
                startActivity(
                    toMain(Intent.ACTION_VIEW)
                        .setDataAndType(file, intent.type)
                        .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                )
            } catch (_: RuntimeException) {
                // The other app handed over a file without the permission to
                // read it. That must not end this one, and a print job with it.
                startActivity(toMain(UNREADABLE))
            }
        }
        finish()
    }

    private fun toMain(action: String) = Intent(this, MainActivity::class.java)
        .setAction(action)
        .addFlags(
            Intent.FLAG_ACTIVITY_NEW_TASK or
                Intent.FLAG_ACTIVITY_CLEAR_TOP or
                Intent.FLAG_ACTIVITY_SINGLE_TOP
        )

    companion object {
        const val UNREADABLE = "com.bostrot.labelfink.UNREADABLE_FILE"
    }
}
