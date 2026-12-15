package tech.softwareologists.vitarca

import android.app.Activity
import android.app.AlertDialog
import android.os.Bundle

class HealthPermissionRationaleActivity : Activity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        AlertDialog.Builder(this)
            .setTitle("VitArca health permissions")
            .setMessage(
                "When you enable health sync, VitArca reads the health types you choose " +
                    "(heart rate, blood pressure, weight, steps, blood glucose, oxygen " +
                    "saturation and respiratory rate) into your selected profile's " +
                    "encrypted medical record. Export writes only the types you enable " +
                    "back to Health Connect. Health Connect contains the device owner's " +
                    "data; select the correct profile before syncing.\n\n" +
                    "These permissions do not authorize sending your health data to a " +
                    "server. Cloud backup and online processing are separate opt-in " +
                    "features. You can deny or revoke individual permissions in Health " +
                    "Connect and disable sync in VitArca at any time."
            )
            .setPositiveButton("Close") { _, _ -> finish() }
            .setOnCancelListener { finish() }
            .show()
    }
}
