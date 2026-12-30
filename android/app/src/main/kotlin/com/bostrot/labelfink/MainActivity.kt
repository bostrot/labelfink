package com.bostrot.labelfink

import android.content.Context
import android.content.Intent
import android.os.Bundle
import android.view.WindowManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private val devicePicker by lazy { DevicePicker(this) }
    private var files: LabelFiles? = null

    // A job that outlived its window: the same app again, not a new one.
    override fun provideFlutterEngine(context: Context): FlutterEngine? =
        PrintJob.engineWithoutWindow()

    override fun shouldDestroyEngineWithHost() = !PrintJob.needs(flutterEngine)

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        PrintJob.attach(this, flutterEngine)
        val messenger = flutterEngine.dartExecutor.binaryMessenger
        MethodChannel(messenger, DevicePicker.CHANNEL).setMethodCallHandler(devicePicker)
        // The other end is lib/printer/screen_light.dart. Needs no permission.
        MethodChannel(messenger, "labelfink/screen").setMethodCallHandler { call, result ->
            if (call.method == "keepOn") {
                val flag = WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON
                if (call.arguments == true) window.addFlags(flag) else window.clearFlags(flag)
                result.success(null)
            } else {
                result.notImplemented()
            }
        }
        val channel = MethodChannel(messenger, LabelFiles.CHANNEL)
        files = LabelFiles(this, channel).also(channel::setMethodCallHandler)
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        // Not again when Android brings the app back from the recent ones.
        val old = intent.flags and Intent.FLAG_ACTIVITY_LAUNCHED_FROM_HISTORY != 0
        if (savedInstanceState == null && !old) open(intent)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        open(intent)
    }

    private fun open(intent: Intent) {
        if (PrintJob.opened(intent)) return
        if (intent.action == OpenFileActivity.UNREADABLE) {
            files?.unreadable()
            return
        }
        val file = intent.data
        if (intent.action == Intent.ACTION_VIEW && file != null) files?.open(file)
    }

    override fun onDestroy() {
        super.onDestroy()
        PrintJob.detach(this)
        files?.close()
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray,
    ) {
        if (PrintJob.onAnswer(this, requestCode, grantResults)) return
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
    }

    @Deprecated("Deprecated in Java")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (devicePicker.onActivityResult(requestCode, resultCode, data)) return
        if (files?.onActivityResult(requestCode, resultCode, data) == true) return
        @Suppress("DEPRECATION")
        super.onActivityResult(requestCode, resultCode, data)
    }
}
