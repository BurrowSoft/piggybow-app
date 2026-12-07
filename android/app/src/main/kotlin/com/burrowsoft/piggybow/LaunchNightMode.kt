package com.burrowsoft.piggybow

import android.app.UiModeManager

/**
 * Me → Appearance as Android 12+'s night mode for Piggybow
 * (UiModeManager.setApplicationNightMode), so the launch screen before
 * Flutter's first frame (the system splash, LaunchTheme, its status-bar
 * icons) takes values or values-night by the app's choice, not the phone's.
 * Android keeps that mode for the app, outside its prefs: Delete all my data
 * sets it back to following the phone, and an uninstall removes it.
 *
 * Only "light" and "dark" fix it; "system", no choice yet, and anything else
 * follow the phone. Set only when it changes, or once with no record
 * ([needsSet]), so a start with nothing new costs no configuration change.
 */
object LaunchNightMode {
    // Flutter's prefs (shared_preferences' legacy API, lib/core/local_prefs.dart):
    // its file, and Me → Appearance's key with the plugin's "flutter." prefix.
    const val FLUTTER_PREFS = "FlutterSharedPreferences"
    const val APPEARANCE_KEY = "flutter.device.appearance"

    // The mode last set, in a file of its own: never in a phone backup
    // (xml/data_extraction_rules.xml takes only journal.db and Flutter's
    // prefs), so a new phone sets it again from the restored choice.
    const val FILE = "piggybow_launch"
    const val LAST = "night_mode"

    fun modeFor(appearance: String?): Int =
        when (appearance) {
            "light" -> UiModeManager.MODE_NIGHT_NO
            "dark" -> UiModeManager.MODE_NIGHT_YES
            else -> UiModeManager.MODE_NIGHT_AUTO
        }

    /**
     * Whether [wanted] must be set: when it differs from the mode last set, and
     * once with no record ([last] null: a first start, or after Android's
     * Clear storage, which may leave Android's mode as it was).
     */
    fun needsSet(last: Int?, wanted: Int): Boolean = last != wanted
}
