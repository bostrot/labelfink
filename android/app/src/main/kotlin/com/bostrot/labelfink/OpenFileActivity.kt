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
            startActivity(
                Intent(this, MainActivity::class.java)
                    .setAction(Intent.ACTION_VIEW)
                    .setDataAndType(file, intent.type)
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
