package tech.softwareologists.vitarca

import android.app.Activity
import android.app.ActivityManager
import android.content.Context
import android.content.DialogInterface
import android.content.Intent
import android.content.pm.PackageManager
import android.hardware.biometrics.BiometricManager
import android.hardware.biometrics.BiometricPrompt
import android.net.Uri
import android.os.Build
import android.os.CancellationSignal
import android.os.StatFs
import android.provider.OpenableColumns
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import android.util.Base64
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.nio.charset.StandardCharsets
import java.security.KeyStore
import java.util.concurrent.atomic.AtomicBoolean
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec

class MainActivity : FlutterActivity() {
    companion object {
        private const val DEVICE_CAPABILITY_CHANNEL = "tech.softwareologists.vitarca/device_capability"
        private const val PDF_PICKER_CHANNEL = "tech.softwareologists.vitarca/pdf_picker"
        private const val BACKUP_FILES_CHANNEL = "tech.softwareologists.vitarca/backup_files"
        private const val SHARE_CHANNEL = "tech.softwareologists.vitarca/share"
        private const val SECURE_STORAGE_CHANNEL = "tech.softwareologists.vitarca/secure_storage"
        private const val BIOMETRIC_AUTH_CHANNEL = "tech.softwareologists.vitarca/biometric_auth"
        private const val HEALTH_CONNECT_CHANNEL = "tech.softwareologists.vitarca/health_connect"
        private const val HEALTH_CONNECT_PACKAGE = "com.google.android.apps.healthdata"
        private const val PICK_PDF_REQUEST_CODE = 10410
        private const val PICK_BACKUP_FILE_REQUEST_CODE = 10411
        private const val SAVE_BACKUP_FILE_REQUEST_CODE = 10412
        private const val BYTES_PER_MIB = 1024L * 1024L
        private const val ANDROID_KEYSTORE = "AndroidKeyStore"
        private const val MASTER_KEY_ALIAS = "tech.softwareologists.vitarca.secure_storage.master_key"
        private const val SECURE_PREFS_NAME = "vitarca_secure_prefs"
        private const val GCM_IV_LENGTH_BYTES = 12
        private const val GCM_TAG_LENGTH_BITS = 128
    }

    private var pendingPdfPickerResult: MethodChannel.Result? = null
    private var pendingFilePickerResult: MethodChannel.Result? = null
    private var pendingFileSaveResult: MethodChannel.Result? = null
    private var pendingSaveBytes: ByteArray? = null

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

        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            SECURE_STORAGE_CHANNEL,
        ).setMethodCallHandler { call, result ->
            handleSecureStorageCall(call.method, call.arguments, result)
        }

        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            BIOMETRIC_AUTH_CHANNEL,
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                "isAvailable" -> result.success(isBiometricAvailable())
                "authenticate" -> {
                    val args = call.arguments as? Map<*, *>
                    val reason = (args?.get("reason") as? String) ?: "Unlock VitArca"
                    authenticateWithBiometrics(reason, result)
                }
                else -> result.notImplemented()
            }
        }

        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            HEALTH_CONNECT_CHANNEL,
        ).setMethodCallHandler { call, result ->
            handleHealthConnectCall(call.method, result)
        }

        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            BACKUP_FILES_CHANNEL,
        ).setMethodCallHandler { call, result ->
            handleBackupFilesCall(call, result)
        }

        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            SHARE_CHANNEL,
        ).setMethodCallHandler { call, result ->
            handleShareCall(call, result)
        }
    }

    private fun handleSecureStorageCall(
        method: String,
        arguments: Any?,
        result: MethodChannel.Result,
    ) {
        val args = arguments as? Map<*, *>
        val key = args?.get("key") as? String
        if (key.isNullOrEmpty()) {
            result.error("INVALID_ARGUMENTS", "Storage key is required.", null)
            return
        }
        val prefs = getSharedPreferences(SECURE_PREFS_NAME, Context.MODE_PRIVATE)
        try {
            when (method) {
                "read" -> {
                    val encoded = prefs.getString(key, null)
                    if (encoded == null) {
                        result.success(null)
                    } else {
                        result.success(decryptString(encoded))
                    }
                }
                "write" -> {
                    val value = args["value"] as? String
                    if (value == null) {
                        result.error("INVALID_ARGUMENTS", "Storage value is required.", null)
                        return
                    }
                    val encrypted = encryptString(value)
                    prefs.edit().putString(key, encrypted).apply()
                    result.success(null)
                }
                "delete" -> {
                    prefs.edit().remove(key).apply()
                    result.success(null)
                }
                "containsKey" -> {
                    result.success(prefs.contains(key))
                }
                else -> result.notImplemented()
            }
        } catch (error: Exception) {
            result.error(
                "KEYSTORE_ERROR",
                error.message ?: "Secure storage operation failed.",
                null,
            )
        }
    }

    private fun getOrCreateMasterKey(): SecretKey {
        val keyStore = KeyStore.getInstance(ANDROID_KEYSTORE).apply { load(null) }
        val existing = keyStore.getKey(MASTER_KEY_ALIAS, null) as? SecretKey
        if (existing != null) {
            return existing
        }
        val generator = KeyGenerator.getInstance(
            KeyProperties.KEY_ALGORITHM_AES,
            ANDROID_KEYSTORE,
        )
        val spec = KeyGenParameterSpec.Builder(
            MASTER_KEY_ALIAS,
            KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT,
        )
            .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
            .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
            .setKeySize(256)
            .build()
        generator.init(spec)
        return generator.generateKey()
    }

    private fun encryptString(plainText: String): String {
        val cipher = Cipher.getInstance("AES/GCM/NoPadding")
        cipher.init(Cipher.ENCRYPT_MODE, getOrCreateMasterKey())
        val iv = cipher.iv
        val cipherBytes = cipher.doFinal(plainText.toByteArray(StandardCharsets.UTF_8))
        val combined = ByteArray(iv.size + cipherBytes.size)
        System.arraycopy(iv, 0, combined, 0, iv.size)
        System.arraycopy(cipherBytes, 0, combined, iv.size, cipherBytes.size)
        return Base64.encodeToString(combined, Base64.NO_WRAP)
    }

    private fun decryptString(encoded: String): String {
        val combined = Base64.decode(encoded, Base64.NO_WRAP)
        require(combined.size > GCM_IV_LENGTH_BYTES) { "Malformed encrypted payload." }
        val iv = combined.copyOfRange(0, GCM_IV_LENGTH_BYTES)
        val cipherBytes = combined.copyOfRange(GCM_IV_LENGTH_BYTES, combined.size)
        val cipher = Cipher.getInstance("AES/GCM/NoPadding")
        val spec = GCMParameterSpec(GCM_TAG_LENGTH_BITS, iv)
        cipher.init(Cipher.DECRYPT_MODE, getOrCreateMasterKey(), spec)
        val plainBytes = cipher.doFinal(cipherBytes)
        return String(plainBytes, StandardCharsets.UTF_8)
    }

    private fun isBiometricAvailable(): Boolean {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            val manager = getSystemService(Context.BIOMETRIC_SERVICE) as? BiometricManager
                ?: return false
            return manager.canAuthenticate(BiometricManager.Authenticators.BIOMETRIC_WEAK) ==
                BiometricManager.BIOMETRIC_SUCCESS
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            return packageManager.hasSystemFeature(PackageManager.FEATURE_FINGERPRINT)
        }
        return false
    }

    private fun authenticateWithBiometrics(
        reason: String,
        result: MethodChannel.Result,
    ) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.P || !isBiometricAvailable()) {
            result.success("notAvailable")
            return
        }
        val replied = AtomicBoolean(false)
        fun replyOnce(outcome: String) {
            if (replied.compareAndSet(false, true)) {
                runOnUiThread { result.success(outcome) }
            }
        }

        val cancellationSignal = CancellationSignal()
        val prompt = BiometricPrompt.Builder(this)
            .setTitle("Unlock VitArca")
            .setSubtitle(reason)
            .setNegativeButton(
                "Use PIN",
                mainExecutor,
                DialogInterface.OnClickListener { _, _ -> replyOnce("cancelled") },
            )
            .build()

        prompt.authenticate(
            cancellationSignal,
            mainExecutor,
            object : BiometricPrompt.AuthenticationCallback() {
                override fun onAuthenticationSucceeded(
                    authResult: BiometricPrompt.AuthenticationResult?,
                ) {
                    replyOnce("authenticated")
                }

                override fun onAuthenticationError(
                    errorCode: Int,
                    errString: CharSequence?,
                ) {
                    val outcome = when (errorCode) {
                        BiometricPrompt.BIOMETRIC_ERROR_CANCELED,
                        BiometricPrompt.BIOMETRIC_ERROR_USER_CANCELED -> "cancelled"
                        BiometricPrompt.BIOMETRIC_ERROR_LOCKOUT,
                        BiometricPrompt.BIOMETRIC_ERROR_LOCKOUT_PERMANENT -> "lockedOut"
                        BiometricPrompt.BIOMETRIC_ERROR_NO_BIOMETRICS,
                        BiometricPrompt.BIOMETRIC_ERROR_HW_NOT_PRESENT,
                        BiometricPrompt.BIOMETRIC_ERROR_HW_UNAVAILABLE -> "notAvailable"
                        else -> "failed"
                    }
                    replyOnce(outcome)
                }
            },
        )
    }

    private fun handleBackupFilesCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "pickFile" -> {
                if (pendingFilePickerResult != null) {
                    result.error("PICKER_BUSY", "A file picker request is already active.", null)
                    return
                }
                pendingFilePickerResult = result
                val intent = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
                    addCategory(Intent.CATEGORY_OPENABLE)
                    type = "*/*"
                }
                @Suppress("DEPRECATION")
                startActivityForResult(intent, PICK_BACKUP_FILE_REQUEST_CODE)
            }
            "saveFile" -> {
                val bytes = call.argument<ByteArray>("bytes")
                if (bytes == null) {
                    result.error("INVALID_ARGS", "Missing file bytes.", null)
                    return
                }
                if (pendingFileSaveResult != null) {
                    result.error("SAVE_BUSY", "A file save request is already active.", null)
                    return
                }
                val suggestedName = call.argument<String>("suggestedFileName")
                    ?.takeIf { it.isNotBlank() } ?: "vitarca-export"
                val mimeType = call.argument<String>("mimeType")
                    ?.takeIf { it.isNotBlank() } ?: "application/octet-stream"
                pendingFileSaveResult = result
                pendingSaveBytes = bytes
                val intent = Intent(Intent.ACTION_CREATE_DOCUMENT).apply {
                    addCategory(Intent.CATEGORY_OPENABLE)
                    type = mimeType
                    putExtra(Intent.EXTRA_TITLE, suggestedName)
                }
                @Suppress("DEPRECATION")
                startActivityForResult(intent, SAVE_BACKUP_FILE_REQUEST_CODE)
            }
            else -> result.notImplemented()
        }
    }

    private fun handleShareCall(call: MethodCall, result: MethodChannel.Result) {
        if (call.method != "shareFile") {
            result.notImplemented()
            return
        }
        val bytes = call.argument<ByteArray>("bytes")
        val rawFileName = call.argument<String>("fileName")
        val mimeType = call.argument<String>("mimeType")
            ?.takeIf { it.isNotBlank() } ?: "application/octet-stream"
        val subject = call.argument<String>("subject")
        if (bytes == null || rawFileName.isNullOrBlank()) {
            result.error("INVALID_ARGS", "Missing fileName or bytes.", null)
            return
        }
        try {
            val safeName = File(rawFileName).name.replace("..", "_").ifBlank { "shared-file" }
            val sharedDir = File(cacheDir, "shared").apply { mkdirs() }
            val outFile = File(sharedDir, safeName)
            outFile.writeBytes(bytes)
            val contentUri = FileProvider.getUriForFile(
                this,
                "$packageName.fileprovider",
                outFile,
            )
            val shareIntent = Intent(Intent.ACTION_SEND).apply {
                type = mimeType
                putExtra(Intent.EXTRA_STREAM, contentUri)
                if (!subject.isNullOrBlank()) {
                    putExtra(Intent.EXTRA_SUBJECT, subject)
                }
                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            }
            val chooser = Intent.createChooser(shareIntent, subject ?: safeName).apply {
                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            }
            startActivity(chooser)
            result.success(true)
        } catch (error: Exception) {
            result.error(
                "SHARE_ERROR",
                error.message ?: "Unable to share file.",
                null,
            )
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
        when (requestCode) {
            PICK_PDF_REQUEST_CODE -> {
                val callback = pendingPdfPickerResult ?: return
                pendingPdfPickerResult = null
                deliverPickedFile(resultCode, data, callback, "PDF_PICK_ERROR", "PDF")
            }
            PICK_BACKUP_FILE_REQUEST_CODE -> {
                val callback = pendingFilePickerResult ?: return
                pendingFilePickerResult = null
                deliverPickedFile(resultCode, data, callback, "FILE_PICK_ERROR", "file")
            }
            SAVE_BACKUP_FILE_REQUEST_CODE -> {
                val callback = pendingFileSaveResult ?: return
                val bytes = pendingSaveBytes
                pendingFileSaveResult = null
                pendingSaveBytes = null
                deliverSavedFile(resultCode, data, bytes, callback)
            }
            else -> super.onActivityResult(requestCode, resultCode, data)
        }
    }

    private fun deliverPickedFile(
        resultCode: Int,
        data: Intent?,
        callback: MethodChannel.Result,
        errorCode: String,
        label: String,
    ) {
        val uri: Uri? = if (resultCode == Activity.RESULT_OK) data?.data else null
        if (uri == null) {
            callback.success(null)
            return
        }
        try {
            val fileName = resolveDisplayName(uri)
            val bytes = contentResolver.openInputStream(uri)?.use { it.readBytes() }
            if (bytes == null) {
                callback.error(errorCode, "Unable to open selected $label.", null)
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
                errorCode,
                error.message ?: "Failed to read selected $label.",
                null,
            )
        }
    }

    private fun deliverSavedFile(
        resultCode: Int,
        data: Intent?,
        bytes: ByteArray?,
        callback: MethodChannel.Result,
    ) {
        val uri: Uri? = if (resultCode == Activity.RESULT_OK) data?.data else null
        if (uri == null || bytes == null) {
            callback.success(null)
            return
        }
        try {
            val stream = contentResolver.openOutputStream(uri, "wt")
                ?: contentResolver.openOutputStream(uri)
            if (stream == null) {
                callback.error("FILE_SAVE_ERROR", "Unable to open destination file.", null)
                return
            }
            stream.use { it.write(bytes) }
            callback.success(resolveDisplayName(uri))
        } catch (error: Exception) {
            callback.error(
                "FILE_SAVE_ERROR",
                error.message ?: "Failed to write destination file.",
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

    private fun handleHealthConnectCall(
        method: String,
        result: MethodChannel.Result,
    ) {
        when (method) {
            "checkAvailability" -> result.success(checkHealthConnectAvailability())
            "grantedPermissions", "requestPermissions" -> {
                if (checkHealthConnectAvailability() != "available") {
                    result.error(
                        "UNAVAILABLE",
                        "Health Connect is not available on this device.",
                        null,
                    )
                } else {
                    result.success(
                        mapOf(
                            "read" to emptyList<String>(),
                            "write" to emptyList<String>(),
                        ),
                    )
                }
            }
            "read" -> {
                if (checkHealthConnectAvailability() != "available") {
                    result.error(
                        "UNAVAILABLE",
                        "Health Connect is not available on this device.",
                        null,
                    )
                } else {
                    result.success(
                        mapOf(
                            "records" to emptyList<Map<String, Any?>>(),
                            "deletedPlatformRecordIds" to emptyList<String>(),
                            "hasMore" to false,
                            "checkpointExpired" to false,
                        ),
                    )
                }
            }
            "write" -> {
                if (checkHealthConnectAvailability() != "available") {
                    result.error(
                        "UNAVAILABLE",
                        "Health Connect is not available on this device.",
                        null,
                    )
                } else {
                    result.success(
                        mapOf(
                            "writtenClientRecordIds" to emptyList<String>(),
                        ),
                    )
                }
            }
            "readClinical" -> {
                result.error(
                    "UNSUPPORTED",
                    "Health Connect medical records are not available in this build.",
                    null,
                )
            }
            else -> result.notImplemented()
        }
    }

    private fun checkHealthConnectAvailability(): String {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
            return "available"
        }
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.P) {
            return "unsupported"
        }
        return try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                packageManager.getPackageInfo(
                    HEALTH_CONNECT_PACKAGE,
                    PackageManager.PackageInfoFlags.of(0),
                )
            } else {
                @Suppress("DEPRECATION")
                packageManager.getPackageInfo(HEALTH_CONNECT_PACKAGE, 0)
            }
            "available"
        } catch (_: PackageManager.NameNotFoundException) {
            "not_installed"
        }
    }
}
