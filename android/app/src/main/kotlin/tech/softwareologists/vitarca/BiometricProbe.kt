package tech.softwareologists.vitarca

/** The biometric availability check that exists on a given Android SDK level. */
enum class BiometricProbe {
    NONE,
    FINGERPRINT_FEATURE,
    CAN_AUTHENTICATE,
    CAN_AUTHENTICATE_WEAK;

    companion object {
        fun forSdk(sdkInt: Int): BiometricProbe = when {
            sdkInt >= 30 -> CAN_AUTHENTICATE_WEAK
            sdkInt >= 29 -> CAN_AUTHENTICATE
            sdkInt >= 28 -> FINGERPRINT_FEATURE
            else -> NONE
        }
    }
}
