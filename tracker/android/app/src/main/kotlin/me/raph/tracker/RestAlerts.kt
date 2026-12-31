package me.raph.tracker

import android.Manifest
import android.app.Activity
import android.app.AlarmManager
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import android.provider.Settings

/**
 * Says that a rest is over while the app is out of sight. Dart decides when
 * (`rest_alerts.dart`), and takes it back once the app is in sight.
 *
 * Exact alarms need a permission that Android 14 gives to no new app by itself,
 * and that Google Play keeps for clocks and calendars. Two alarms do without:
 *
 * - One for this process ([listener]). It is exact, and the usual one: a phone
 *   that is locked with the app in front keeps the process. Android drops it
 *   when it freezes the process, some seconds after another app is opened.
 * - One that outlives the process ([hop]). It is inexact: Android may deliver
 *   it late by up to 3/4 of the wait, but by nothing when that is under 10
 *   seconds (maxTriggerTime in AlarmManagerService). So it is set for 4/7 of the
 *   wait, which is at the latest the end of the rest, then again for what is
 *   left.
 *
 * With Battery Saver on, Android lets a hidden app have only a few alarms an
 * hour. One that comes far too late is dropped.
 *
 * Everything here runs on the main thread.
 */
class RestAlerts : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val due = intent.getLongExtra(DUE, 0)
        // Sent just before it was taken back or set anew.
        if (expected != null && expected != due) return
        expected = due
        val app = context.applicationContext
        val left = due - SystemClock.elapsedRealtime()
        if (left > SOONEST) return hop(app, due)
        // Too soon for an alarm. The phone stays awake until finish().
        val broadcast = goAsync()
        main.postDelayed({
            ring(app, due)
            broadcast.finish()
        }, left.coerceAtLeast(0))
    }

    companion object {
        /** What a tap on the notification opens [MainActivity] with. */
        const val OPEN = "me.raph.tracker.REST_OVER"
        const val PERMISSION_REQUEST = 7301

        private const val CHANNEL = "rest"
        private const val ID = 1
        private const val DUE = "due"
        private const val NONE = -1L

        /** An alarm any sooner is delivered after this long (MIN_FUTURITY). */
        private const val SOONEST = 5_000L

        /** An inexact alarm any sooner is exact (MIN_FUZZABLE_INTERVAL). */
        private const val EXACT_WITHIN = 10_000L
        private const val TOO_LATE = 30_000L

        private val main = Handler(Looper.getMainLooper())

        /**
         * The end of the rest to tell of, in the time since the phone started;
         * [NONE] after [clear]. Null in a process that an alarm started, which
         * knows nothing but what the alarm says.
         */
        private var expected: Long? = null
        private var listener: AlarmManager.OnAlarmListener? = null

        /** False when the phone would not show it. */
        fun schedule(context: Context, wait: Long): Boolean {
            clear(context)
            if (access(context) != "allowed") return false
            val due = SystemClock.elapsedRealtime() + wait
            expected = due
            val exact = AlarmManager.OnAlarmListener { ring(context, due) }
            listener = exact
            alarms(context).setExact(AlarmManager.ELAPSED_REALTIME_WAKEUP, due, CHANNEL, exact, main)
            hop(context, due)
            // Sooner than both. Android lets the process be for that long.
            if (wait < SOONEST) main.postDelayed({ ring(context, due) }, wait)
            return true
        }

        fun clear(context: Context) {
            cancelAlarms(context)
            expected = NONE
            notifications(context).cancel(ID)
        }

        private fun cancelAlarms(context: Context) {
            listener?.let(alarms(context)::cancel)
            listener = null
            alarms(context).cancel(hopIntent(context, 0))
        }

        private fun hop(context: Context, due: Long) {
            val now = SystemClock.elapsedRealtime()
            val left = due - now
            val at = if (left < EXACT_WITHIN) due else now + left * 4 / 7
            alarms(context).setAndAllowWhileIdle(
                AlarmManager.ELAPSED_REALTIME_WAKEUP, at, hopIntent(context, due))
        }

        private fun hopIntent(context: Context, due: Long) = PendingIntent.getBroadcast(
            context, 0, Intent(context, RestAlerts::class.java).putExtra(DUE, due),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)

        private fun ring(context: Context, due: Long) {
            // The other alarm was first, or it was taken back.
            if (expected != due) return
            expected = NONE
            cancelAlarms(context)
            if (SystemClock.elapsedRealtime() - due > TOO_LATE) return
            makeChannel(context)
            val open = PendingIntent.getActivity(
                context, 0,
                Intent(OPEN, null, context, MainActivity::class.java)
                    .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK),
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
            notifications(context).notify(ID, builder(context)
                .setSmallIcon(R.drawable.ic_rest)
                .setContentTitle("Rest is over")
                .setCategory(Notification.CATEGORY_REMINDER)
                .setVisibility(Notification.VISIBILITY_PUBLIC)
                .setContentIntent(open)
                .setAutoCancel(true)
                .build())
        }

        @Suppress("DEPRECATION") // Before channels.
        private fun builder(context: Context) =
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                Notification.Builder(context, CHANNEL)
            } else {
                Notification.Builder(context)
                    .setPriority(Notification.PRIORITY_HIGH)
                    .setDefaults(Notification.DEFAULT_ALL)
            }

        private fun makeChannel(context: Context) {
            if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
            // Made again it stays as the person set it.
            notifications(context).createNotificationChannel(
                NotificationChannel(CHANNEL, "Rest timer", NotificationManager.IMPORTANCE_HIGH)
                    .apply { enableVibration(true) })
        }

        /** The name of a `RestAlertAccess`. */
        fun access(context: Context): String {
            val manager = notifications(context)
            val off = Build.VERSION.SDK_INT >= Build.VERSION_CODES.O &&
                manager.getNotificationChannel(CHANNEL)?.importance == NotificationManager.IMPORTANCE_NONE
            return when {
                manager.areNotificationsEnabled() && !off -> "allowed"
                mayAsk(context) -> "unasked"
                else -> "refused"
            }
        }

        /** Asks the person, once ever; false when there is nothing to ask. */
        fun ask(activity: Activity): Boolean {
            if (!mayAsk(activity)) return false
            kept(activity).edit().putBoolean(ASKED, true).apply()
            activity.requestPermissions(
                arrayOf(Manifest.permission.POST_NOTIFICATIONS), PERMISSION_REQUEST)
            return true
        }

        /** Android has no word for whether it was asked. */
        private const val ASKED = "asked"
        private fun kept(context: Context) =
            context.getSharedPreferences("rest_alerts", Context.MODE_PRIVATE)

        private fun mayAsk(context: Context) =
            Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU &&
                context.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) !=
                PackageManager.PERMISSION_GRANTED &&
                !kept(context).getBoolean(ASKED, false)

        fun openSettings(activity: Activity) {
            // The channel is listed there from its first notification on.
            makeChannel(activity)
            val page = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS)
                    .putExtra(Settings.EXTRA_APP_PACKAGE, activity.packageName)
            } else {
                Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
                    Uri.fromParts("package", activity.packageName, null))
            }
            activity.startActivity(page)
        }

        private fun alarms(context: Context) = context.getSystemService(AlarmManager::class.java)
        private fun notifications(context: Context) =
            context.getSystemService(NotificationManager::class.java)
    }
}
