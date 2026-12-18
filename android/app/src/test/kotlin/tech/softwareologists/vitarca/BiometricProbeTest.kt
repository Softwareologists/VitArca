package tech.softwareologists.vitarca

import org.junit.Assert.assertEquals
import org.junit.Test

class BiometricProbeTest {
    @Test fun eachSdkLevelUsesAProbeThatExistsAtThatLevel() {
        assertEquals(BiometricProbe.NONE, BiometricProbe.forSdk(27))
        assertEquals(BiometricProbe.FINGERPRINT_FEATURE, BiometricProbe.forSdk(28))
        assertEquals(BiometricProbe.CAN_AUTHENTICATE, BiometricProbe.forSdk(29))
        assertEquals(BiometricProbe.CAN_AUTHENTICATE_WEAK, BiometricProbe.forSdk(30))
        assertEquals(BiometricProbe.CAN_AUTHENTICATE_WEAK, BiometricProbe.forSdk(35))
    }
}
