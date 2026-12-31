package me.raph.tracker

import android.content.ContentResolver
import android.content.Context
import android.content.Intent
import android.content.pm.ApplicationInfo
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.text.format.DateFormat
import android.view.HapticFeedbackConstants
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit

/**
 * Hands shared splits to Flutter: a `.tracksplit` file opened from Quick
 * Share, Files or a chat, or a `trackersplit:` link from a QR code, passed on
 * by [OpenSplitActivity]. Each is kept until Dart takes it ("take"), and Dart
 * is told when one arrives ("available"), so nothing is lost on a cold start.
 *
 * The home screen has to start this activity, so any app can. It takes
 * nothing from them but an address, and never runs a second time:
 *
 * - Flutter obeys some extras of an intent whoever sent it: an unknown
 *   "background_mode" closed the app at once. [plain] drops them.
 * - For an app that waits for a result, Android makes a second copy inside
 *   that app, whatever the manifest says. That copy ([isCopy]) runs nothing of
 *   the app, opens the real one and is gone.
 */
class MainActivity : FlutterActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        plain(intent)
        super.onCreate(savedInstanceState)
        if (isCopy) {
            startActivity(Intent(this, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
            finish()
            return
        }
        // Android opens an app it had closed with the intent that first opened
        // it. That split was handled then.
        val reopened = savedInstanceState != null ||
            intent.flags and Intent.FLAG_ACTIVITY_LAUNCHED_FROM_HISTORY != 0
        if (!reopened) receive(intent)
    }

    /**
     * Whether an app that waits for a result started this. Asked once: Android
     * forgets who waits as soon as this finishes.
     */
    private val isCopy by lazy { callingActivity != null }

    // An engine Flutter makes itself starts Dart at once. This one waits for
    // onStart, which an activity that finishes in onCreate never reaches.
    override fun provideFlutterEngine(context: Context): FlutterEngine? =
        if (isCopy) FlutterEngine(context, null, false) else null

    override fun shouldDestroyEngineWithHost() = isCopy || super.shouldDestroyEngineWithHost()

    /**
     * Takes the extras off [intent], except in a build Flutter's tools drive
     * with them.
     */
    private fun plain(intent: Intent) {
        val tooled = applicationInfo.flags and ApplicationInfo.FLAG_DEBUGGABLE != 0
        if (!tooled) intent.replaceExtras(null as Bundle?)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        // The channels below belong to the engine that runs.
        if (isCopy) return
        channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "tracker/incoming").also {
            it.setMethodCallHandler { call, result ->
                when (call.method) {
                    "take" -> {
                        result.success(ArrayList(pending))
                        pending.clear()
                    }
                    else -> result.notImplemented()
                }
            }
        }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "tracker/dates")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "read" -> result.success(mapOf("monthFirst" to monthFirst()))
                    else -> result.notImplemented()
                }
            }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "tracker/haptics")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "success" -> {
                        feel(HapticFeedbackConstants.CONFIRM, before11 = HapticFeedbackConstants.VIRTUAL_KEY)
                        result.success(null)
                    }
                    "error" -> {
                        feel(HapticFeedbackConstants.REJECT, before11 = HapticFeedbackConstants.LONG_PRESS)
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }
        restChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "tracker/rest").also {
            it.setMethodCallHandler { call, result ->
                when (call.method) {
                    "schedule" -> result.success(
                        RestAlerts.schedule(applicationContext, call.arguments<Number>()!!.toLong()))
                    "clear" -> {
                        RestAlerts.clear(applicationContext)
                        result.success(null)
                    }
                    "access" -> result.success(RestAlerts.access(this))
                    "ask" ->
                        if (RestAlerts.ask(this)) {
                            restAnswer = result
                        } else {
                            result.success(RestAlerts.access(this))
                        }
                    "settings" -> {
                        RestAlerts.openSettings(this)
                        result.success(null)
                    }
                    "takeOpened" -> {
                        result.success(restOpened)
                        restOpened = false
                    }
                    else -> result.notImplemented()
                }
            }
        }
    }

    /** Waits for the person to answer whether the app may send notifications. */
    private var restAnswer: MethodChannel.Result? = null

    override fun onRequestPermissionsResult(
        requestCode: Int, permissions: Array<out String>, grantResults: IntArray
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode != RestAlerts.PERMISSION_REQUEST) return
        restAnswer?.success(RestAlerts.access(this))
        restAnswer = null
    }

    /**
     * Plays [effect], or [before11] where Android does not know it yet: the
     * same stand-ins as AndroidX's HapticFeedbackConstantsCompat.
     */
    private fun feel(effect: Int, before11: Int) {
        val known = Build.VERSION.SDK_INT >= Build.VERSION_CODES.R
        window.decorView.performHapticFeedback(if (known) effect else before11)
    }

    /**
     * Whether the phone's dates put the month before the day. The 24-hour
     * switch is not read here: Flutter follows it by itself on Android.
     */
    private fun monthFirst(): Boolean? = try {
        val order = DateFormat.getDateFormatOrder(this)
        order.indexOf('M') < order.indexOf('d')
    } catch (e: IllegalArgumentException) {
        null
    }

    override fun onNewIntent(intent: Intent) {
        plain(intent)
        super.onNewIntent(intent)
        setIntent(intent)
        receive(intent)
    }

    private fun receive(intent: Intent?) {
        if (intent?.action == RestAlerts.OPEN) {
            restOpened = true
            restChannel?.invokeMethod("opened", null)
            return
        }
        if (intent?.action != Intent.ACTION_VIEW) return
        val uri = intent.data ?: return
        val resolver = applicationContext.contentResolver
        // One thread, so files arrive in the order they were opened.
        reader.execute {
            // Null for a file that can't be read: Dart says so.
            val bytes = if (uri.scheme == "trackersplit") uri.toString().toByteArray() else read(resolver, uri)
            main.post {
                // Two of the largest files at most: more would run out of memory.
                val waiting = pending.sumOf { it?.size ?: 0 }
                pending.add(bytes?.takeIf { waiting + it.size <= 2 * (MAX_BYTES + 1) })
                channel?.invokeMethod("available", null)
            }
        }
    }

    private fun read(resolver: ContentResolver, uri: Uri): ByteArray? {
        val file = opener.submit<ByteArray?> {
            resolver.openInputStream(uri)?.use { input ->
                val out = ByteArrayOutputStream()
                val buffer = ByteArray(16 * 1024)
                // Past the limit is enough for Dart to say it is too big.
                while (out.size() <= MAX_BYTES && !Thread.interrupted()) {
                    val count = input.read(buffer)
                    if (count < 0) break
                    out.write(buffer, 0, count)
                }
                out.toByteArray().let { it.copyOf(minOf(it.size, MAX_BYTES + 1)) }
            }
        }
        return try {
            file.get(READ_SECONDS, TimeUnit.SECONDS)
        } catch (e: Exception) {
            // Whatever went wrong there, running out of memory included.
            file.cancel(true)
            null
        }
    }

    // Shared by every instance, so a file still being read when the activity
    // is recreated reaches the new one. Touched on the main thread only.
    companion object {
        private val pending = mutableListOf<ByteArray?>()
        private var channel: MethodChannel? = null
        private var restOpened = false
        private var restChannel: MethodChannel? = null
        private val reader = Executors.newSingleThreadExecutor()
        private val main = Handler(Looper.getMainLooper())
        private const val MAX_BYTES = 12 * 1024 * 1024 // maxSharedFileBytes

        // The app a file is in may never answer, which nothing can stop: that
        // thread is left behind, so that the files opened after it still open.
        private val opener = Executors.newCachedThreadPool()
        private const val READ_SECONDS = 20L
    }
}
