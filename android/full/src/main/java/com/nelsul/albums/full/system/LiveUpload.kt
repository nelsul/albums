package com.nelsul.albums.full.system

import android.app.Notification
import android.os.Build
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.text.format.Formatter
import com.nelsul.albums.core.Repo
import com.nelsul.albums.core.upload.UploadJob
import com.nelsul.albums.core.upload.Uploads
import com.nelsul.albums.full.MainActivity
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.FlowPreview
import kotlinx.coroutines.flow.combine
import kotlinx.coroutines.flow.sample
import kotlinx.coroutines.launch

/**
 * The upload's progress: "Enviando para Curitiba", files and bytes, the bar. On Android 16 a Live Update
 * (a promoted ongoing notification with ProgressStyle: on the lock screen and as a status bar chip),
 * Android's equivalent of the iOS Live Activity; before it, an ongoing notification with a progress bar.
 * It goes away when everything has arrived.
 */
object LiveUpload {
	private const val CHANNEL = "uploads-live"
	private const val ID = 4242

	@OptIn(FlowPreview::class)
	fun start(context: Context, scope: CoroutineScope) {
		val nm = context.getSystemService(NotificationManager::class.java)
		nm.createNotificationChannel(NotificationChannel(CHANNEL, "Progresso dos envios", NotificationManager.IMPORTANCE_DEFAULT).apply { setSound(null, null); enableVibration(false) })
		scope.launch {
			combine(Uploads.jobs, Uploads.sent) { jobs, sent -> jobs to sent }.sample(1000).collect { (jobs, sent) ->
				// The batch: everything not yet cleared, while anything is still on its way.
				val batch = jobs.filter { it.state != UploadJob.State.Failed }
				if (batch.none { it.active }) { nm.cancel(ID); return@collect }
				val done = batch.count { it.state == UploadJob.State.Done }
				val total = batch.sumOf { it.size }.coerceAtLeast(1)
				val bytes = batch.sumOf { j -> if (j.state == UploadJob.State.Done || j.state == UploadJob.State.Finishing) j.size else sent[j.id] ?: (j.etags.size * j.partSize).coerceAtMost(j.size) }
				val pct = (bytes * 100 / total).toInt().coerceIn(0, 100)
				val albumId = batch.first { it.active }.albumId
				val title = Repo.albums.value?.firstOrNull { it.id == albumId }?.title
				val waitingWifi = batch.any { it.active && it.wifiOnly } && sent.isEmpty()
				val open = PendingIntent.getActivity(context, 7, Intent(context, MainActivity::class.java).putExtra("album", albumId)
					.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP), PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
				val b = Notification.Builder(context, CHANNEL)
					.setSmallIcon(com.nelsul.albums.core.R.drawable.ic_upload)
					.setContentTitle(if (title != null) "Enviando para $title" else "Enviando fotos")
					.setContentText(if (waitingWifi) "Esperando o Wi-Fi" else "$done de ${batch.size} · ${Formatter.formatShortFileSize(context, bytes)} de ${Formatter.formatShortFileSize(context, total)}")
					.setOngoing(true)
					.setOnlyAlertOnce(true)
					.setContentIntent(open)
				if (Build.VERSION.SDK_INT >= 36) {
					b.setStyle(Notification.ProgressStyle().setProgress(pct).setStyledByProgress(true)).setShortCriticalText("$pct%")
					// Promoted (the status bar chip) from Android 16's first quarterly release.
					if (Build.VERSION.SDK_INT_FULL >= Build.VERSION_CODES_FULL.BAKLAVA_1) b.setRequestPromotedOngoing(true)
				} else b.setProgress(100, pct, false)
				runCatching { nm.notify(ID, b.build()) }
			}
		}
	}
}
