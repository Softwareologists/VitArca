package tech.softwareologists.vitarca

import androidx.health.connect.client.records.HeartRateRecord
import androidx.health.connect.client.records.metadata.Metadata
import org.junit.Assert.*
import org.junit.Test
import java.time.Instant

class HealthRecordCodecTest {
    private val time = "2026-12-15T10:00:00Z"

    private fun row(type: String, unit: String, value: Double, id: String = type): Map<String, Any> = mapOf(
        "typeId" to type, "unit" to unit, "value" to value,
        "time" to time, "clientRecordId" to id,
    )

    @Test fun bloodPressurePreservesBothValuesAndClientIds() {
        val batch = HealthRecordCodec.decode("BloodPressure", listOf(
            row("blood_pressure_diastolic", "mm[Hg]", 80.0, "diastolic/id"),
            row("blood_pressure_systolic", "mm[Hg]", 120.0, "systolic:id"),
        ))
        assertEquals(listOf("diastolic/id", "systolic:id"), batch.clientIds)
        val output = HealthRecordCodec.encode(batch.records.single())
        assertEquals(listOf(120.0, 80.0), output.map { it["value"] })
        assertEquals(listOf("systolic:id", "diastolic/id"), output.map { it["clientRecordId"] })
        assertEquals(listOf("mm[Hg]", "mm[Hg]"), output.map { it["unit"] })
    }

    @Test fun incompleteOrAmbiguousBloodPressureFailsBeforeWriting() {
        for (rows in listOf(
            listOf(row("blood_pressure_systolic", "mm[Hg]", 120.0)),
            listOf(row("blood_pressure_systolic", "mm[Hg]", 120.0, "one"),
                row("blood_pressure_systolic", "mm[Hg]", 130.0, "two")),
        )) {
            assertThrows(IllegalArgumentException::class.java) { HealthRecordCodec.decode("BloodPressure", rows) }
        }
    }

    @Test fun scalarVitalsRoundTripInDartUnits() {
        for ((key, input) in listOf(
            "Weight" to row("body_weight", "kg", 72.5),
            "BloodGlucose" to row("blood_glucose", "mg/dL", 99.0),
            "OxygenSaturation" to row("oxygen_saturation", "%", 98.0),
            "RespiratoryRate" to row("respiratory_rate", "/min", 16.0),
        )) {
            val encoded = HealthRecordCodec.encode(HealthRecordCodec.decode(key, listOf(input)).records.single()).single()
            assertEquals(input["typeId"], encoded["typeId"])
            assertEquals(input["value"], encoded["value"])
            assertEquals(input["unit"], encoded["unit"])
            assertEquals(input["clientRecordId"], encoded["clientRecordId"])
            assertEquals(time, encoded["time"])
        }
    }

    @Test fun intervalWritesRequireEndTimeAndIntegralCounts() {
        val steps = row("steps", "steps", 100.0)
        assertThrows(IllegalArgumentException::class.java) { HealthRecordCodec.decode("Steps", listOf(steps)) }
        val valid = steps + ("endTime" to "2026-12-15T10:01:00Z")
        val output = HealthRecordCodec.encode(HealthRecordCodec.decode("Steps", listOf(valid)).records.single()).single()
        assertEquals(100L, output["value"])
        assertEquals(valid["endTime"], output["endTime"])
        assertThrows(IllegalArgumentException::class.java) {
            HealthRecordCodec.decode("Steps", listOf(valid + ("value" to 1.5)))
        }
    }

    @Test fun heartRateSamplesProduceOneStableIntervalAverage() {
        val start = Instant.parse(time)
        val record = HeartRateRecord(start, null, start.plusSeconds(60), null,
            listOf(HeartRateRecord.Sample(start, 60), HeartRateRecord.Sample(start.plusSeconds(30), 80)),
            Metadata.manualEntry(clientRecordId = "heart-rate"))
        val output = HealthRecordCodec.encode(record).single()
        assertEquals(70.0, output["value"])
        assertEquals("heart_rate", output["typeId"])
        assertEquals(start.plusSeconds(60).toString(), output["endTime"])
    }

    @Test fun mismatchedUnitsAndNonFiniteValuesAreRejected() {
        assertThrows(IllegalArgumentException::class.java) {
            HealthRecordCodec.decode("BloodGlucose", listOf(row("blood_glucose", "mmol/L", 5.0)))
        }
        assertThrows(IllegalArgumentException::class.java) {
            HealthRecordCodec.decode("Weight", listOf(row("body_weight", "kg", Double.NaN)))
        }
    }
}
