package me.raph.tracker

import android.content.Intent
import android.net.Uri
import android.text.format.DateFormat
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream

/**
 * Hands shared splits to Flutter: a `.tracksplit` file opened from Quick
 * Share, Files or a chat, or a `trackersplit:` link from a QR code. Each is
 * kept until Dart takes it ("take"), and Dart is told when one arrives
 * ("available"), so nothing is lost on a cold start.
 */
class MainActivity : FlutterActivity() {
    private val pending = mutableListOf<String>()
    private var channel: MethodChannel? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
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
        receive(intent)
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
        super.onNewIntent(intent)
        setIntent(intent)
        receive(intent)
    }

    private fun receive(intent: Intent?) {
        if (intent?.action != Intent.ACTION_VIEW) return
        val uri = intent.data ?: return
        // Handled once: a recreated activity sees the same intent again.
        intent.action = Intent.ACTION_MAIN
        val text = if (uri.scheme == "trackersplit") uri.toString() else read(uri)
        if (text == null) return
        pending.add(text)
        channel?.invokeMethod("available", null)
    }

    private fun read(uri: Uri): String? = try {
        contentResolver.openInputStream(uri)?.use { input ->
            val out = ByteArrayOutputStream()
            val buffer = ByteArray(16 * 1024)
            while (true) {
                val count = input.read(buffer)
                if (count < 0) break
                out.write(buffer, 0, count)
                if (out.size() > MAX_BYTES) return null
            }
            out.toString(Charsets.UTF_8.name())
        }
    } catch (e: Exception) {
        null
    }

    companion object {
        private const val MAX_BYTES = 2 * 1024 * 1024
    }
}
