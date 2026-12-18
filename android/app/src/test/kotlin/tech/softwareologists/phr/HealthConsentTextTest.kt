package tech.softwareologists.phr

import org.junit.Assert.*
import org.junit.Test

class HealthConsentTextTest {
    @Test fun readOnlyRequestNamesTheTypeAndOmitsTheWriteClause() {
        val message = HealthConsentText.message(setOf("HeartRate"), emptySet())
        assertTrue(message, message.startsWith("WellStrand will read heart rate into the selected profile. "))
        assertFalse(message, message.contains("write"))
    }

    @Test fun mixedRequestListsUserFacingNamesForBothDirections() {
        val message = HealthConsentText.message(listOf("Weight", "Steps", "Sleep"), listOf("BloodPressure"))
        assertTrue(message, message.startsWith(
            "WellStrand will read body weight, steps and sleep duration into the selected profile " +
                "and write blood pressure to Health Connect. "))
    }

    @Test fun everySupportedTypeHasAUserFacingName() {
        assertEquals(HealthRecordCodec.types.keys, HealthConsentText.names.keys)
    }
}
