package tech.softwareologists.phr

import android.app.Activity
import android.app.AlertDialog
import android.os.Bundle

class HealthPermissionRationaleActivity : Activity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        AlertDialog.Builder(this, R.style.HealthDialogTheme)
            .setTitle("WellStrand health permissions")
            .setMessage(
                "WellStrand copies the health data you allow into the profile you pick. " +
                    "Health Connect holds the phone owner's data, so pick the right " +
                    "profile first. Export writes back to Health Connect only the types " +
                    "you turn on. WellStrand uses menstrual data only to show the cycle day " +
                    "next to hormone and iron results.\n\n" +
                    "WellStrand sends this data to a server only if you turn on cloud backup. " +
                    "You can change these permissions in Health Connect or turn off sync " +
                    "in WellStrand at any time."
            )
            .setPositiveButton("Close") { _, _ -> finish() }
            .setOnCancelListener { finish() }
            .show()
    }
}
