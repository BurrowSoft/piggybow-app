package com.burrowsoft.piggybow

import android.app.Activity
import android.content.Intent
import android.os.Bundle

/**
 * Where the home-screen shortcut's "Add a spend" lands first
 * (res/xml/shortcuts.xml).
 *
 * Android starts a static shortcut with NEW_TASK and CLEAR_TASK, and a
 * shortcut can't change that. Aimed at PiggybowActivity, CLEAR_TASK finished a
 * running app, and a half-typed spend in its open sheet was lost. This
 * activity has no window and a task of its own (taskAffinity ""), so
 * CLEAR_TASK clears only that. It passes "Add a spend" to PiggybowActivity with
 * NEW_TASK alone, as the widget's "+" does: a running app hears it in
 * onNewIntent and keeps its open sheet, and a closed one starts as before.
 * Then it's gone (noHistory, and never in Recents).
 *
 * Only the action is passed on: nothing from the intent this was started
 * with (no extra, so never the widget's), so nothing can be passed through
 * it. It isn't exported: the launcher starts a shortcut as this app.
 */
class AddSpendShortcutActivity : Activity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        startActivity(
            Intent(this, PiggybowActivity::class.java)
                .setAction(PiggybowActivity.ACTION_ADD_SPEND)
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK),
        )
        // Before onResume: a NoDisplay activity must finish first.
        finish()
    }
}
