package tech.softwareologists.vitarca

import androidx.health.connect.client.records.BodyFatRecord
import androidx.health.connect.client.records.ExerciseSessionRecord
import androidx.health.connect.client.records.HeartRateRecord
import androidx.health.connect.client.records.HeartRateVariabilityRmssdRecord
import androidx.health.connect.client.records.HeightRecord
import androidx.health.connect.client.records.MenstruationPeriodRecord
import androidx.health.connect.client.records.RestingHeartRateRecord
import androidx.health.connect.client.records.SleepSessionRecord
import androidx.health.connect.client.records.metadata.Metadata
import androidx.health.connect.client.units.Length
import androidx.health.connect.client.units.Percentage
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

    @Test fun bloodPressureDeleteTargetsTheWrittenPairId() {
        val rows = listOf(
            row("blood_pressure_diastolic", "mm[Hg]", 80.0, "diastolic/id"),
            row("blood_pressure_systolic", "mm[Hg]", 120.0, "systolic:id"),
        )
        val written = HealthRecordCodec.decode("BloodPressure", rows).records.single()
        assertEquals(
            mapOf(written.metadata.clientRecordId to listOf("systolic:id", "diastolic/id")),
            HealthRecordCodec.deleteTargets("BloodPressure", rows),
        )
    }

    @Test fun bloodPressureDeleteSkipsAnUnpairedValue() {
        val lone = row("blood_pressure_systolic", "mm[Hg]", 130.0, "lone") + ("time" to "2026-12-15T11:00:00Z")
        val targets = HealthRecordCodec.deleteTargets("BloodPressure", listOf(
            row("blood_pressure_diastolic", "mm[Hg]", 80.0, "diastolic"),
            row("blood_pressure_systolic", "mm[Hg]", 120.0, "systolic"),
            lone,
        ))
        assertEquals(listOf(listOf("systolic", "diastolic")), targets.values.toList())
    }

    @Test fun scalarDeleteTargetsEachRowId() {
        val rows = listOf(
            row("blood_glucose", "mg/dL", 99.0, "glucose-1"),
            row("blood_glucose", "mg/dL", 104.0, "glucose-2"),
        )
        assertEquals(
            mapOf("glucose-1" to listOf("glucose-1"), "glucose-2" to listOf("glucose-2")),
            HealthRecordCodec.deleteTargets("BloodGlucose", rows),
        )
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

    @Test fun sleepSessionEncodesAsMinutesAtItsStart() {
        val start = Instant.parse("2026-12-14T23:00:00Z")
        val end = Instant.parse("2026-12-15T06:30:00Z")
        val out = HealthRecordCodec.encode(
            SleepSessionRecord(start, null, end, null, metadata = Metadata.manualEntry())).single()
        assertEquals("sleep_duration", out["typeId"])
        assertEquals(450L, out["value"])
        assertEquals("min", out["unit"])
        assertEquals(start.toString(), out["time"])
    }

    @Test fun otherNewRecordsEncodeInDartUnits() {
        val at = Instant.parse(time)
        val meta = Metadata.manualEntry()
        val cases = listOf(
            Triple(RestingHeartRateRecord(at, null, 58, meta), "resting_heart_rate" to 58L, "/min"),
            Triple(HeartRateVariabilityRmssdRecord(at, null, 42.5, meta), "hrv_rmssd" to 42.5, "ms"),
            Triple(ExerciseSessionRecord(at, null, at.plusSeconds(1800), null,
                meta, ExerciseSessionRecord.EXERCISE_TYPE_RUNNING), "exercise_minutes" to 30L, "min"),
            Triple(HeightRecord(at, null, Length.meters(1.75), meta), "body_height" to 175.0, "cm"),
            Triple(BodyFatRecord(at, null, Percentage(21.5), meta), "body_fat" to 21.5, "%"),
            Triple(MenstruationPeriodRecord(at, null, at.plusSeconds(5 * 86400), null, meta),
                "menstrual_period" to 1, "1"),
        )
        for ((record, expected, unit) in cases) {
            val out = HealthRecordCodec.encode(record).single()
            assertEquals(expected.first, out["typeId"])
            assertEquals(expected.second, out["value"])
            assertEquals(unit, out["unit"])
            assertEquals(time, out["time"])
        }
    }
}
