package com.nelsul.albums.core

import android.Manifest
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.pm.PackageManager
import android.util.Log
import androidx.core.app.NotificationCompat
import androidx.core.app.NotificationManagerCompat
import androidx.core.content.ContextCompat
import androidx.work.Constraints
import androidx.work.CoroutineWorker
import androidx.work.ExistingPeriodicWorkPolicy
import androidx.work.NetworkType
import androidx.work.PeriodicWorkRequestBuilder
import androidx.work.WorkManager
import androidx.work.WorkerParameters
import java.util.concurrent.TimeUnit

/**
 * System notifications without a push service: every 15 minutes (Android's shortest period, only with
 * a network, batched with other apps' work) the app asks the API what's new and shows what it hasn't
 * shown yet. Real-time push (FCM) needs keys from a Firebase project; this works without them.
 */
object NotificationCheck {
	const val CHANNEL = "activity"
	private const val WORK = "notification-check"
	private const val PREF = "notified-until"

	/** The app's launcher activity, opened by a tap on a notification (set by the app). */
	var launcher: Class<*>? = null

	fun init(context: Context) {
		context.getSystemService(NotificationManager::class.java)
			.createNotificationChannel(NotificationChannel(CHANNEL, "Curtidas, comentários e fotos novas", NotificationManager.IMPORTANCE_DEFAULT))
		val req = PeriodicWorkRequestBuilder<Worker>(15, TimeUnit.MINUTES)
			.setConstraints(Constraints.Builder().setRequiredNetworkType(NetworkType.CONNECTED).build())
			.build()
		WorkManager.getInstance(context).enqueueUniquePeriodicWork(WORK, ExistingPeriodicWorkPolicy.KEEP, req)
	}

	/** One check right away (debug builds, for testing what the periodic one does). */
	fun runNow(context: Context) {
		WorkManager.getInstance(context).enqueue(androidx.work.OneTimeWorkRequestBuilder<Worker>().build())
	}

	/** Everything up to now counts as shown (called when the list is opened, and on login). */
	fun markShown(context: Context, until: String) {
		prefs(context).edit().putString(PREF, until).apply()
	}

	private fun instant(s: String): java.time.Instant = runCatching { java.time.OffsetDateTime.parse(s).toInstant() }.getOrDefault(java.time.Instant.EPOCH)

	private fun prefs(context: Context) = context.getSharedPreferences("notifications", Context.MODE_PRIVATE)

	/** The unread notifications newer than the last shown, as system notifications. */
	suspend fun check(context: Context) {
		if (TokenStore.token == null) return
		val list = Api.notifications()
		val shown = prefs(context).getString(PREF, null)
		// First run on this phone: don't flood it with the past.
		if (shown == null) {
			list.items.firstOrNull()?.let { markShown(context, it.createdAt) }
			return
		}
		// Times compared as instants: the strings' precision varies (Go trims trailing zeros).
		val since = instant(shown)
		val fresh = list.items.filter { !it.read && instant(it.createdAt).isAfter(since) }
		if (fresh.isEmpty()) return
		markShown(context, fresh.first().createdAt)
		if (ContextCompat.checkSelfPermission(context, Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED) return
		val nm = NotificationManagerCompat.from(context)
		fresh.take(5).forEach { n ->
			// Lite opens the list; the full app opens the photo (or the album) the notification is about.
			val open = launcher?.let {
				val i = android.content.Intent(context, it).putExtra("open", "notifications").putExtra("album", n.albumId)
					.addFlags(android.content.Intent.FLAG_ACTIVITY_NEW_TASK or android.content.Intent.FLAG_ACTIVITY_CLEAR_TOP)
				n.mediaId?.let { m -> i.putExtra("media", m) }
				PendingIntent.getActivity(context, n.id.hashCode(), i, PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
			}
			nm.notify(n.id.hashCode(), NotificationCompat.Builder(context, CHANNEL)
				.setSmallIcon(R.drawable.ic_notification)
				.setContentTitle(n.albumTitle)
				.setContentText(n.text)
				.setStyle(NotificationCompat.BigTextStyle().bigText(n.text))
				.setAutoCancel(true)
				.setContentIntent(open)
				.setGroup("activity")
				.build())
		}
	}

	class Worker(context: Context, params: WorkerParameters) : CoroutineWorker(context, params) {
		override suspend fun doWork(): Result = try {
			check(applicationContext)
			Result.success()
		} catch (e: ApiError) {
			if (e.isUnauthorized) Result.success() else Result.retry()
		} catch (e: Exception) {
			Log.w("NotificationCheck", "check failed: ${e.message}")
			Result.retry()
		}
	}
}
