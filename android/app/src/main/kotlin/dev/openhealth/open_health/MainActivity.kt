package dev.openhealth.open_health

import android.app.ActivityManager
import android.content.Context
import android.os.Build
import android.os.StatFs
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    companion object {
        private const val DEVICE_CAPABILITY_CHANNEL = "dev.openhealth/device_capability"
        private const val BYTES_PER_MIB = 1024L * 1024L
    }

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
