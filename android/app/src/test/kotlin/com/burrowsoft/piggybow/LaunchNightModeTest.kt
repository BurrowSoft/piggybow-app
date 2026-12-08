package com.burrowsoft.piggybow

import android.app.UiModeManager
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

/**
 * Me → Appearance as the app's night mode: only "light" and "dark" fix it,
 * everything else follows the phone; and it's set only when it changes.
 */
class LaunchNightModeTest {
    @Test
    fun lightAndDarkFixIt() {
        assertEquals(UiModeManager.MODE_NIGHT_NO, LaunchNightMode.modeFor("light"))
        assertEquals(UiModeManager.MODE_NIGHT_YES, LaunchNightMode.modeFor("dark"))
    }

    @Test
    fun systemNoChoiceAndAnythingElseFollowThePhone() {
        for (appearance in listOf("system", null, "", "Dark", "LIGHT", "night", "auto")) {
            assertEquals(appearance.toString(), UiModeManager.MODE_NIGHT_AUTO, LaunchNightMode.modeFor(appearance))
        }
    }

    @Test
    fun setOnlyWhenItChanges() {
        // No record (a first start, or after Clear storage, which may leave
        // Android's mode as it was): set once, AUTO too.
        for (mode in listOf(UiModeManager.MODE_NIGHT_AUTO, UiModeManager.MODE_NIGHT_NO, UiModeManager.MODE_NIGHT_YES)) {
            assertTrue(LaunchNightMode.needsSet(null, mode))
        }
        // The same again: nothing.
        for (mode in listOf(UiModeManager.MODE_NIGHT_AUTO, UiModeManager.MODE_NIGHT_NO, UiModeManager.MODE_NIGHT_YES)) {
            assertFalse(LaunchNightMode.needsSet(mode, mode))
        }
        // A change, back to the phone's too.
        assertTrue(LaunchNightMode.needsSet(UiModeManager.MODE_NIGHT_YES, UiModeManager.MODE_NIGHT_NO))
        assertTrue(LaunchNightMode.needsSet(UiModeManager.MODE_NIGHT_YES, UiModeManager.MODE_NIGHT_AUTO))
        assertTrue(LaunchNightMode.needsSet(UiModeManager.MODE_NIGHT_NO, UiModeManager.MODE_NIGHT_AUTO))
    }
}
