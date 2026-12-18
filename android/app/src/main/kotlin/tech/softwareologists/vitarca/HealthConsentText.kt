package tech.softwareologists.vitarca

/** Builds the "Allow health sync?" dialog text from platform keys, using the names the Health sync screen shows. */
internal object HealthConsentText {
    val names: Map<String, String> = mapOf(
        "HeartRate" to "heart rate",
        "BloodPressure" to "blood pressure",
        "Weight" to "body weight",
        "Steps" to "steps",
        "BloodGlucose" to "blood glucose",
        "OxygenSaturation" to "oxygen saturation",
        "RespiratoryRate" to "respiratory rate",
        "RestingHeartRate" to "resting heart rate",
        "HeartRateVariability" to "heart rate variability",
        "Sleep" to "sleep duration",
        "Exercise" to "exercise minutes",
        "Height" to "height",
        "BodyFat" to "body fat",
        "Menstruation" to "menstrual cycle",
    )

    fun message(read: Collection<String>, write: Collection<String>): String {
        val clauses = listOfNotNull(
            read.takeIf { it.isNotEmpty() }?.let { "read ${list(it)} into the selected profile" },
            write.takeIf { it.isNotEmpty() }?.let { "write ${list(it)} to Health Connect" },
        )
        return "VitArca will ${clauses.joinToString(" and ")}. " +
            "Health Connect holds the phone owner's data, so pick that owner's " +
            "profile before syncing. You choose the permissions on the next " +
            "screen and can revoke them in Health Connect at any time."
    }

    private fun list(keys: Collection<String>): String {
        val labels = keys.map { names[it] ?: it }
        return if (labels.size < 2) labels.joinToString() else
            labels.dropLast(1).joinToString(", ") + " and " + labels.last()
    }
}
