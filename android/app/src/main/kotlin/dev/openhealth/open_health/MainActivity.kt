package dev.openhealth.open_health

import android.app.Activity
import android.app.ActivityManager
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.StatFs
import android.provider.OpenableColumns
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    companion object {
        private const val DEVICE_CAPABILITY_CHANNEL = "dev.openhealth/device_capability"
        private const val PDF_PICKER_CHANNEL = "dev.openhealth/pdf_picker"
        private const val PICK_PDF_REQUEST_CODE = 10410
        private const val BYTES_PER_MIB = 1024L * 1024L
    }

    private var pendingPdfPickerResult: MethodChannel.Result? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            DEVICE_CAPABILITY_CHANNEL,
        ).setMethodCallHandler { call, result ->
            if (call.method == "getDeviceCapabilities") {
                result.success(readDeviceCapabilities())
            } else {
                result.notImplemented()
            }
        }

        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            PDF_PICKER_CHANNEL,
        ).setMethodCallHandler { call, result ->
            if (call.method == "pickPdf") {
                launchPdfPicker(result)
            } else {
                result.notImplemented()
            }
        }
    }

    private fun launchPdfPicker(result: MethodChannel.Result) {
        if (pendingPdfPickerResult != null) {
            result.error("PICKER_BUSY", "A PDF picker request is already active.", null)
            return
        }
        pendingPdfPickerResult = result
        val intent = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
            addCategory(Intent.CATEGORY_OPENABLE)
            type = "application/pdf"
        }
        @Suppress("DEPRECATION")
        startActivityForResult(intent, PICK_PDF_REQUEST_CODE)
    }

    @Suppress("DEPRECATION")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (requestCode != PICK_PDF_REQUEST_CODE) {
            super.onActivityResult(requestCode, resultCode, data)
            return
        }
        val callback = pendingPdfPickerResult
        pendingPdfPickerResult = null
        if (callback == null) return

        val uri: Uri? = if (resultCode == Activity.RESULT_OK) data?.data else null
        if (uri == null) {
            callback.success(null)
            return
        }

        try {
            val fileName = resolveDisplayName(uri)
            val bytes = contentResolver.openInputStream(uri)?.use { it.readBytes() }
            if (bytes == null) {
                callback.error("PDF_PICK_ERROR", "Unable to open selected PDF.", null)
                return
            }
            callback.success(
                mapOf(
                    "fileName" to fileName,
                    "bytes" to bytes,
                ),
            )
        } catch (error: Exception) {
            callback.error(
                "PDF_PICK_ERROR",
                error.message ?: "Failed to read selected PDF.",
                null,
            )
        }
    }

    private fun resolveDisplayName(uri: Uri): String {
        contentResolver.query(
            uri,
            arrayOf(OpenableColumns.DISPLAY_NAME),
            null,
            null,
            null,
        )?.use { cursor ->
            if (cursor.moveToFirst()) {
                val index = cursor.getColumnIndex(OpenableColumns.DISPLAY_NAME)
                if (index >= 0) {
                    val value = cursor.getString(index)
                    if (!value.isNullOrBlank()) {
                        return value
                    }
                }
            }
        }
        return "report.pdf"
    }

    private fun readDeviceCapabilities(): Map<String, Any?> {
        val activityManager =
            getSystemService(Context.ACTIVITY_SERVICE) as ActivityManager
        val memoryInfo = ActivityManager.MemoryInfo()
        activityManager.getMemoryInfo(memoryInfo)

        val statFs = StatFs(filesDir.absolutePath)
        val freeStorageMb = (statFs.availableBytes / BYTES_PER_MIB).toInt()
        val totalRamMb = (memoryInfo.totalMem / BYTES_PER_MIB).toInt()
        val availableRamMb = (memoryInfo.availMem / BYTES_PER_MIB).toInt()

        val rawSocModel = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            Build.SOC_MODEL
        } else {
            Build.HARDWARE
        }
        val socModel = if (
            rawSocModel.isNullOrBlank() ||
            rawSocModel.equals("unknown", ignoreCase = true)
        ) {
            Build.HARDWARE
        } else {
            rawSocModel
        }

        return mapOf(
            "totalRamMb" to totalRamMb,
            "availableRamMb" to availableRamMb,
            "freeStorageMb" to freeStorageMb,
            "isLowRamDevice" to activityManager.isLowRamDevice,
            "socModel" to socModel,
            "cpuCores" to Runtime.getRuntime().availableProcessors(),
            "platform" to "android",
        )
    }
}
