package com.burrowsoft.piggybow

import android.app.UiModeManager
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.pm.ApplicationInfo
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.provider.OpenableColumns
import android.provider.Settings
import android.util.Log
import android.view.accessibility.AccessibilityManager
import androidx.activity.result.contract.ActivityResultContracts
import com.burrowsoft.piggybow.widget.PiggybowWidget
import com.burrowsoft.piggybow.widget.WidgetStore
import com.google.android.play.core.review.ReviewInfo
import com.google.android.play.core.review.ReviewManager
import com.google.android.play.core.review.ReviewManagerFactory
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.FileOutputStream
import java.util.concurrent.Executors

// FlutterFragmentActivity: local_auth (app lock biometrics) needs it.
class PiggybowActivity : FlutterFragmentActivity() {
    // The home-screen shortcut's action (res/xml/shortcuts.xml), kept until
    // Flutter takes it (lib/core/launch_actions.dart).
    private var launchAction: String? = null
    private var settings: MethodChannel? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        // Not on a re-creation: that start was answered the first time.
        if (savedInstanceState == null) noteLaunchAction(intent)
        // Me → Appearance as the app's night mode, from the saved choice (a
        // phone-backup restore or an update brings the choice, never the
        // mode): this start's launch screen was the phone's, the next one
        // is the app's. Nothing new, nothing set.
        setNightMode(savedAppearance())
    }

    // Me → Appearance as saved by Flutter (LaunchNightMode), read directly:
    // no engine, no channel. Null when there's none, or it can't be read.
    private fun savedAppearance(): String? =
        try {
            getSharedPreferences(LaunchNightMode.FLUTTER_PREFS, Context.MODE_PRIVATE)
                .getString(LaunchNightMode.APPEARANCE_KEY, null)
        } catch (e: Exception) {
            null
        }

    // Android 12+: [appearance] as Piggybow's own night mode, kept by Android
    // for the next start's launch screen; only when it changes. Before
    // Android 12, or if it fails, the launch screen follows the phone, as before.
    private fun setNightMode(appearance: String?) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.S) return
        try {
            val wanted = LaunchNightMode.modeFor(appearance)
            val store = getSharedPreferences(LaunchNightMode.FILE, Context.MODE_PRIVATE)
            val last = if (store.contains(LaunchNightMode.LAST)) store.getInt(LaunchNightMode.LAST, 0) else null
            if (!LaunchNightMode.needsSet(last, wanted)) return
            val manager = getSystemService(UiModeManager::class.java) ?: return
            manager.setApplicationNightMode(wanted)
            store.edit().putInt(LaunchNightMode.LAST, wanted).apply()
        } catch (e: Exception) {
            // Not set: tried again at the next change or start.
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        // The app already open: tell Flutter one is waiting.
        if (noteLaunchAction(intent)) settings?.invokeMethod(LAUNCH_ACTION, null)
    }

    // "Add a spend" from the shortcut or the widget's "+", or the widget
    // itself, unless Android is replaying an old start from the recent apps.
    // From the widget, Flutter brings the app lock back first.
    private fun noteLaunchAction(intent: Intent?): Boolean {
        if (intent == null) return false
        if ((intent.flags and Intent.FLAG_ACTIVITY_LAUNCHED_FROM_HISTORY) != 0) return false
        val fromWidget = intent.getBooleanExtra(EXTRA_FROM_WIDGET, false)
        launchAction = when (intent.action) {
            ACTION_ADD_SPEND -> if (fromWidget) WIDGET_ADD_SPEND else ADD_SPEND
            ACTION_OPEN_FROM_WIDGET -> WIDGET_OPEN
            else -> return false
        }
        return true
    }

    // Feature 21, restoring a backup file: the phone's own document picker
    // (no storage permission), and nothing copied anywhere. The file's size is
    // checked first, and at most the limit + 1 bytes are ever read, even when
    // the size is unknown, so a big video can't fill the memory. A file whose
    // first bytes aren't what every backup starts with is read no further.
    private var pendingPick: MethodChannel.Result? = null
    private var pickLimit = 0L
    private var pickStarts = ByteArray(0)
    private val reader = Executors.newSingleThreadExecutor()
    private val main = Handler(Looper.getMainLooper())
    private val openDocument =
        registerForActivityResult(ActivityResultContracts.OpenDocument()) { uri ->
            onPicked(uri)
        }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        // Me → "Open settings" when Piggybow's notifications are off
        // (decisions 63 and 67). No permission and no plugin: the phone's own
        // screens.
        val channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, SETTINGS_CHANNEL)
        settings = channel
        channel
            .setMethodCallHandler { call, result ->
                if (call.method == OPEN_NOTIFICATION_SETTINGS) {
                    // Its notification settings; if those can't open, the
                    // app's details; if neither can, nothing (the notice
                    // already says where to go).
                    for (intent in listOf(notificationSettings(), appDetails())) {
                        try {
                            startActivity(intent)
                            break
                        } catch (e: Exception) {
                            // The next one.
                        }
                    }
                    result.success(null)
                } else if (call.method == ANDROID_SDK) {
                    // The Android version, read once at start-up: Android 7
                    // can't draw dark navigation-bar icons (lib/core/system_bars.dart).
                    result.success(Build.VERSION.SDK_INT)
                } else if (call.method == CLEAR_WIDGET) {
                    // Delete everything (lib/features/me/me_actions.dart),
                    // whatever Plus says: the widget's store gone, and every
                    // widget drawn again from nothing (F-WG-1).
                    WidgetStore.clear(this)
                    PiggybowWidget.drawAll(this)
                    result.success(null)
                } else if (call.method == ACTION_TIMEOUT) {
                    // How long a message with a button stays by touch
                    // (lib/core/action_snack.dart, F-UNDO-1).
                    val asked = (call.arguments as? Number)?.toInt() ?: 0
                    result.success(actionTimeout(asked))
                } else if (call.method == TAKE_LAUNCH_ACTION) {
                    // The shortcut's action, once: taking it clears it.
                    result.success(launchAction)
                    launchAction = null
                } else if (call.method == UPDATE_WIDGET) {
                    // The home-screen widget's snapshot (lib/features/widget):
                    // kept, then every widget on the home screen drawn from it.
                    val snapshot = call.arguments as? String
                    if (snapshot != null) {
                        WidgetStore.save(this, snapshot)
                        PiggybowWidget.drawAll(this)
                    }
                    result.success(null)
                } else if (call.method == SET_NIGHT_MODE) {
                    // Me → Appearance changed, or Delete everything (lib/core/device.dart).
                    setNightMode(call.arguments as? String)
                    result.success(null)
                } else if (call.method == APP_ICON) {
                    // The app icon on now (feature 44): the enabled launcher alias's pig.
                    result.success(currentIcon())
                } else if (call.method == SET_APP_ICON) {
                    // Another app icon: Flutter asks only as the app goes to the
                    // background, so nothing closes under the person's finger.
                    val alias = ICON_ALIASES[call.arguments as? String]
                    if (alias == null) {
                        result.error("unknown-icon", null, null)
                    } else {
                        setIcon(alias)
                        result.success(null)
                    }
                } else {
                    result.notImplemented()
                }
            }
        // Restore from a file (lib/backup/backup_flow.dart): one pick at a time.
        // And backup format v2's key (BackupKey.kt): off the main thread, one
        // at a time, its bounds checked before any key.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, BACKUP_CHANNEL)
            .setMethodCallHandler { call, result ->
                if (call.method == PBKDF2_SHA256) {
                    BackupKeyMaker.make(
                        call.argument<ByteArray>("password"),
                        call.argument<ByteArray>("salt"),
                        call.argument<Any>("iterations"),
                        result,
                    )
                } else if (call.method != OPEN_BACKUP_FILE) {
                    result.notImplemented()
                } else if (pendingPick != null) {
                    result.error("busy", "a file is already being picked", null)
                } else {
                    pendingPick = result
                    pickLimit = (call.argument<Number>("maxBytes") ?: 0).toLong()
                    pickStarts = (call.argument<String>("starts") ?: "").toByteArray(Charsets.UTF_8)
                    try {
                        // Any file: a .piggybow file has no registered type.
                        openDocument.launch(arrayOf("*/*"))
                    } catch (e: Exception) {
                        pendingPick = null
                        result.error("unavailable", e.message, null)
                    }
                }
            }
        // The store's rating prompt (lib/features/rating/rating_prompt.dart),
        // at a happy moment: Play In-App Review, no plugin.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, REVIEW_CHANNEL)
            .setMethodCallHandler { call, result ->
                if (call.method == REQUEST_REVIEW) {
                    requestReview(result)
                } else {
                    result.notImplemented()
                }
            }
    }

    // Play decides whether its dialog shows (it keeps its own quota), and
    // never says whether it did: Flutter is answered once the flow is over.
    // Any failure is answered the same way, quietly: no error, no retry.
    private fun requestReview(result: MethodChannel.Result) {
        reviewLog("review: asked")
        try {
            val manager = ReviewManagerFactory.create(this)
            manager.requestReviewFlow().addOnCompleteListener { request ->
                if (request.isSuccessful) {
                    launchReview(manager, request.result, result)
                } else {
                    reviewLog("review: flow unavailable")
                    result.success(null)
                }
            }
        } catch (e: Exception) {
            reviewLog("review: flow unavailable")
            result.success(null)
        }
    }

    private fun launchReview(manager: ReviewManager, info: ReviewInfo, result: MethodChannel.Result) {
        try {
            manager.launchReviewFlow(this, info).addOnCompleteListener {
                reviewLog("review: flow done")
                result.success(null)
            }
        } catch (e: Exception) {
            reviewLog("review: flow unavailable")
            result.success(null)
        }
    }

    // Each step of the review, for a tester reading logcat: debug builds
    // only, and nothing about the person. Play never says whether its dialog
    // showed, so "flow done" says only that the flow ended.
    private fun reviewLog(line: String) {
        if ((applicationInfo.flags and ApplicationInfo.FLAG_DEBUGGABLE) != 0) Log.i("Piggybow", line)
    }

    override fun onDestroy() {
        reader.shutdown()
        super.onDestroy()
    }

    private fun onPicked(uri: Uri?) {
        val result = pendingPick ?: return
        pendingPick = null
        if (uri == null) {
            result.success(null)
            return
        }
        val limit = pickLimit
        val starts = pickStarts
        reader.execute {
            val answer: Map<String, Any?> =
                try {
                    readPicked(uri, limit, starts)
                } catch (e: Exception) {
                    mapOf("unreadable" to true)
                }
            main.post { result.success(answer) }
        }
    }

    // The picked file's name, and a copy of it in the app's own cache
    // (restore/picked-….piggybow, its own name each pick: Dart reads it from
    // there and deletes it, and what's left is swept at each start) unless it's larger than [limit]:
    // by its SIZE when the provider knows it, and while copying either way
    // (an unknown size is never taken as small). Nor when its first bytes
    // aren't [starts]: copying stops as soon as they're in. Copied 64 KB at a
    // time, so the file is never whole in memory; a copy that stops short is
    // deleted.
    private fun readPicked(uri: Uri, limit: Long, starts: ByteArray): Map<String, Any?> {
        var name: String? = null
        var size: Long? = null
        contentResolver.query(
            uri,
            arrayOf(OpenableColumns.DISPLAY_NAME, OpenableColumns.SIZE),
            null,
            null,
            null,
        )?.use { cursor ->
            if (cursor.moveToFirst()) {
                val n = cursor.getColumnIndex(OpenableColumns.DISPLAY_NAME)
                val s = cursor.getColumnIndex(OpenableColumns.SIZE)
                if (n >= 0 && !cursor.isNull(n)) name = cursor.getString(n)
                if (s >= 0 && !cursor.isNull(s)) size = cursor.getLong(s)
            }
        }
        val known = size
        if (known != null && known > limit) {
            return mapOf("name" to name, "tooLarge" to true)
        }
        val folder = File(cacheDir, RESTORE_FOLDER)
        folder.mkdirs()
        // Its own name each pick: a copy the screen still holds is never
        // overwritten.
        val copy = File.createTempFile("picked-", ".piggybow", folder)
        val head = ByteArray(starts.size)
        var headRead = 0
        var whole = false
        try {
            val input =
                contentResolver.openInputStream(uri)
                    ?: return mapOf("name" to name, "unreadable" to true)
            input.use { stream ->
                FileOutputStream(copy).use { out ->
                    val buffer = ByteArray(64 * 1024)
                    var total = 0L
                    while (true) {
                        val read = stream.read(buffer)
                        if (read < 0) break
                        total += read
                        if (total > limit) return mapOf("name" to name, "tooLarge" to true)
                        if (headRead < head.size) {
                            val n = minOf(read, head.size - headRead)
                            System.arraycopy(buffer, 0, head, headRead, n)
                            headRead += n
                            if (headRead == head.size) {
                                if (!head.contentEquals(starts)) return mapOf("name" to name, "notBackup" to true)
                            }
                        }
                        out.write(buffer, 0, read)
                    }
                }
            }
            // Shorter than how every backup starts.
            if (headRead < head.size) return mapOf("name" to name, "notBackup" to true)
            whole = true
            return mapOf("name" to name, "path" to copy.absolutePath)
        } finally {
            // A copy that stopped short, or failed: gone.
            if (!whole) copy.delete()
        }
    }

    // Android 10+: the phone's "Time to take action" (Accessibility settings)
    // for a message with text and a button, when it asks for longer than
    // [asked] ms; Flutter takes the longer of the two. Before Android 10, or
    // with no answer, [asked].
    private fun actionTimeout(asked: Int): Int {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) return asked
        val manager = getSystemService(Context.ACCESSIBILITY_SERVICE) as? AccessibilityManager
        return manager?.getRecommendedTimeoutMillis(
            asked,
            AccessibilityManager.FLAG_CONTENT_TEXT or AccessibilityManager.FLAG_CONTENT_CONTROLS,
        ) ?: asked
    }

    // The launcher aliases (AndroidManifest.xml), one per app icon, exactly one enabled.
    private fun aliasComponent(alias: String) = ComponentName(this, "com.burrowsoft.piggybow$alias")

    private fun isEnabled(alias: String): Boolean =
        when (packageManager.getComponentEnabledSetting(aliasComponent(alias))) {
            PackageManager.COMPONENT_ENABLED_STATE_ENABLED -> true
            PackageManager.COMPONENT_ENABLED_STATE_DISABLED -> false
            // As the manifest has it: only the happy pig's alias is on.
            else -> alias == DEFAULT_ICON_ALIAS
        }

    private fun currentIcon(): String? = ICON_ALIASES.entries.firstOrNull { isEnabled(it.value) }?.key

    // The chosen icon's alias on first, then every other off, so the app always has a launcher
    // entry; the app kept alive (DONT_KILL_APP). The launcher redraws in its own time.
    private fun setIcon(alias: String) {
        packageManager.setComponentEnabledSetting(
            aliasComponent(alias),
            PackageManager.COMPONENT_ENABLED_STATE_ENABLED,
            PackageManager.DONT_KILL_APP,
        )
        for (other in ICON_ALIASES.values) {
            if (other == alias) continue
            packageManager.setComponentEnabledSetting(
                aliasComponent(other),
                PackageManager.COMPONENT_ENABLED_STATE_DISABLED,
                PackageManager.DONT_KILL_APP,
            )
        }
    }

    // Android 8+: Piggybow's own notification settings; before that, its app
    // details page, where notifications are switched.
    private fun notificationSettings(): Intent =
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS)
                .putExtra(Settings.EXTRA_APP_PACKAGE, packageName)
        } else {
            appDetails()
        }

    private fun appDetails(): Intent =
        Intent(
            Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
            Uri.fromParts("package", packageName, null),
        )

    companion object {
        // The same names as lib/core/device.dart and lib/backup/backup_flow.dart
        // (tests check both sides).
        const val SETTINGS_CHANNEL = "com.burrowsoft.piggybow/settings"

        // The app icon choice (lib/features/app_icon/app_icon.dart): each icon's launcher alias.
        const val APP_ICON = "appIcon"
        const val SET_APP_ICON = "setAppIcon"
        const val DEFAULT_ICON_ALIAS = ".MainActivity"
        val ICON_ALIASES =
            mapOf(
                "happy" to DEFAULT_ICON_ALIAS,
                "calm" to ".IconCalm",
                "delighted" to ".IconDelighted",
                "sleepy" to ".IconSleepy",
            )
        const val OPEN_NOTIFICATION_SETTINGS = "openNotificationSettings"
        const val ANDROID_SDK = "androidSdk"
        const val ACTION_TIMEOUT = "actionTimeout"
        const val SET_NIGHT_MODE = "setNightMode"
        const val TAKE_LAUNCH_ACTION = "takeLaunchAction"
        const val LAUNCH_ACTION = "launchAction"
        const val ADD_SPEND = "addSpend"
        const val WIDGET_ADD_SPEND = "widgetAddSpend"
        const val WIDGET_OPEN = "widgetOpen"

        // The shortcut's intent action (res/xml/shortcuts.xml, one per flavour).
        const val ACTION_ADD_SPEND = "com.burrowsoft.piggybow.action.ADD_SPEND"

        // The home-screen widget's taps (widget/PiggybowWidget.kt): the app,
        // and the "+" (ACTION_ADD_SPEND with this extra).
        const val ACTION_OPEN_FROM_WIDGET = "com.burrowsoft.piggybow.action.OPEN_FROM_WIDGET"
        const val EXTRA_FROM_WIDGET = "com.burrowsoft.piggybow.extra.FROM_WIDGET"

        // lib/features/widget/widget_sync.dart's ChannelWidgetBridge.method.
        const val UPDATE_WIDGET = "updateWidget"

        // ChannelWidgetBridge.clearMethod: Delete everything's.
        const val CLEAR_WIDGET = "clearWidget"

        const val BACKUP_CHANNEL = "com.burrowsoft.piggybow/backup"
        const val OPEN_BACKUP_FILE = "openBackupFile"
        const val PBKDF2_SHA256 = "pbkdf2Sha256"

        // Where a picked backup file's copy goes: cacheDir/restore.
        const val RESTORE_FOLDER = "restore"

        // lib/features/rating/rating_prompt.dart's reviewChannel and its method.
        const val REVIEW_CHANNEL = "com.burrowsoft.piggybow/review"
        const val REQUEST_REVIEW = "requestReview"
    }
}
