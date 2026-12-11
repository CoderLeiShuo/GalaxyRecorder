package com.leishuo.galaxyrecorder

/**
 * Hotspot parameters of the car QR code.
 *
 * The original app keeps the encryption type and the hidden flag of the QR code and hands
 * both to the system Wi-Fi selector. Dropping them makes WPA3 hotspots and hidden hotspots
 * impossible to join, so the same fields are parsed here.
 */
internal object RecorderHotspot {
    /** The QR encryption type; WPA/WPA2/WPA3/SAE/NOPASS are accepted by the original app. */
    fun type(data: Map<String, Any?>, password: String): String {
        val raw = (data["type"] as? String ?: "").trim().uppercase()
        if (raw.isNotEmpty()) return raw
        return if (password.isEmpty()) "NOPASS" else "WPA"
    }

    /** Hidden hotspots do not broadcast their name and need the explicit hidden flag. */
    fun hidden(data: Map<String, Any?>): Boolean = when (val value = data["hidden"]) {
        is Boolean -> value
        is String -> value.trim().equals("true", ignoreCase = true)
        else -> false
    }

    /** The passphrase mode used by the system Wi-Fi selector for the given QR type. */
    fun passphrase(type: String): String = when (type) {
        "WPA3", "SAE" -> "WPA3"
        "NOPASS" -> "NOPASS"
        else -> "WPA2"
    }
}
