package com.bostrot.labelfink

import android.app.Activity
import android.bluetooth.BluetoothDevice
import android.bluetooth.le.ScanResult
import android.companion.AssociationRequest
import android.companion.BluetoothLeDeviceFilter
import android.companion.CompanionDeviceManager
import android.content.Intent
import android.content.IntentSender
import android.content.pm.PackageManager
import android.os.Build
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.util.regex.Pattern

/**
 * The system's own list of nearby devices, for Android 8 to 11. A scan by the
 * app itself would need the location permission there; this does not.
 */
class DevicePicker(private val activity: Activity) : MethodChannel.MethodCallHandler {
    private var pending: MethodChannel.Result? = null

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        if (call.method == "pick") pick(result) else result.notImplemented()
    }

    private fun pick(result: MethodChannel.Result) {
        val supported = Build.VERSION.SDK_INT < Build.VERSION_CODES.S &&
            activity.packageManager.hasSystemFeature(PackageManager.FEATURE_COMPANION_DEVICE_SETUP)
        val manager = activity.getSystemService(CompanionDeviceManager::class.java)
        if (!supported || manager == null) {
            result.error("unsupported", null, null)
            return
        }
        if (pending != null) {
            result.error("busy", null, null)
            return
        }
        pending = result
        val request = AssociationRequest.Builder()
            .addDeviceFilter(
                BluetoothLeDeviceFilter.Builder()
                    .setNamePattern(Pattern.compile("^\\s*[Pp]2[12].*"))
                    .build()
            )
            .build()
        try {
            @Suppress("DEPRECATION")
            manager.associate(request, object : CompanionDeviceManager.Callback() {
                @Deprecated("Replaced in Android 13; this runs up to 11 only")
                override fun onDeviceFound(chooser: IntentSender) {
                    try {
                        activity.startIntentSenderForResult(chooser, REQUEST, null, 0, 0, 0)
                    } catch (_: IntentSender.SendIntentException) {
                        finish(null)
                    }
                }

                // Also when nothing was found in time.
                override fun onFailure(error: CharSequence?) = finish(null)
            }, null)
        } catch (_: RuntimeException) {
            finish(null)
        }
    }

    /** Whether this answer was for the picker. */
    fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?): Boolean {
        if (requestCode != REQUEST) return false
        val device = if (resultCode == Activity.RESULT_OK) chosen(data) else null
        finish(device)
        return true
    }

    @Suppress("DEPRECATION")
    private fun chosen(data: Intent?): Map<String, String>? {
        val extra = data?.getParcelableExtra<android.os.Parcelable>(
            CompanionDeviceManager.EXTRA_DEVICE
        )
        val scan = extra as? ScanResult
        val device = scan?.device ?: extra as? BluetoothDevice ?: return null
        val name = scan?.scanRecord?.deviceName ?: device.name ?: "P21"
        return mapOf("id" to device.address, "name" to name)
    }

    private fun finish(device: Map<String, String>?) {
        pending?.success(device)
        pending = null
    }

    companion object {
        const val CHANNEL = "labelfink/device_picker"
        private const val REQUEST = 2101
    }
}
