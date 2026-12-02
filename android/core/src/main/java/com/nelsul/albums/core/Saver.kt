package com.nelsul.albums.core

import android.app.DownloadManager
import android.app.NotificationChannel
import android.app.NotificationManager
import android.content.Context
import android.net.Uri
import android.os.Environment
import androidx.work.BackoffPolicy
import androidx.work.Constraints
import androidx.work.ExistingWorkPolicy
import androidx.work.NetworkType
import androidx.work.OneTimeWorkRequestBuilder
import androidx.work.OutOfQuotaPolicy
import androidx.work.WorkManager
import androidx.work.workDataOf
import java.util.Locale
import java.util.concurrent.TimeUnit

/**
 * Saves originals, as they were sent (HEIC, 4K video), to the phone's gallery, in DCIM/Albums. People pick
 * how they show there first ([ask]):
 * - **with the original date** (on the day they were taken): the system's download manager does it. It goes
 *   on with the app closed, shows its progress in a notification and needs no storage permission.
 * - **as new** (on top of the gallery): [SaveWorker], which writes today's date over the one inside the file.
 * The links are signed, so no token is sent.
 */
object Saver {
	const val CHANNEL = "saves"
	private const val WORK = "save-to-gallery"

	/** Queues the ones that can be saved; returns how many. */
	fun save(ctx: Context, items: List<Media>, asNew: Boolean): Int {
		val ready = items.filter { it.canSave }
		if (ready.isEmpty()) return 0
		if (asNew) saveAsNew(ctx, ready) else saveOriginal(ctx, ready)
		return ready.size
	}

	private fun saveOriginal(ctx: Context, ready: List<Media>) {
		val dm = ctx.getSystemService(DownloadManager::class.java) ?: return
		for (m in ready) {
			val req = DownloadManager.Request(Uri.parse(m.url))
				.setTitle(m.saveName)
				.setDescription("Albums")
				.setNotificationVisibility(DownloadManager.Request.VISIBILITY_VISIBLE_NOTIFY_COMPLETED)
				.setDestinationInExternalPublicDir(Environment.DIRECTORY_DCIM, "Albums/${m.saveName}")
			if (m.contentType.isNotEmpty()) req.setMimeType(m.contentType)
			runCatching { dm.enqueue(req) }
		}
	}

	/** One after the other, oldest first: each gets the time it's saved, so the newest ends on top, as in the album. */
	private fun saveAsNew(ctx: Context, ready: List<Media>) {
		ctx.getSystemService(NotificationManager::class.java)
			.createNotificationChannel(NotificationChannel(CHANNEL, "Salvar na galeria", NotificationManager.IMPORTANCE_LOW))
		val reqs = ready.sortedWith(Feeds.order.reversed()).map { m ->
			OneTimeWorkRequestBuilder<SaveWorker>()
				.setInputData(workDataOf(SaveWorker.URL to m.url, SaveWorker.NAME to m.saveName, SaveWorker.MIME to m.contentType, SaveWorker.VIDEO to m.isVideo))
				.setConstraints(Constraints.Builder().setRequiredNetworkType(NetworkType.CONNECTED).build())
				.setBackoffCriteria(BackoffPolicy.EXPONENTIAL, 15, TimeUnit.SECONDS)
				.setExpedited(OutOfQuotaPolicy.RUN_AS_NON_EXPEDITED_WORK_REQUEST)
				.addTag("save")
				.build()
		}
		var chain = WorkManager.getInstance(ctx).beginUniqueWork(WORK, ExistingWorkPolicy.APPEND_OR_REPLACE, reqs.first())
		for (r in reqs.drop(1)) chain = chain.then(r)
		chain.enqueue()
	}

	/** What to tell after queueing [n] of [asked]. */
	fun message(n: Int, asked: Int) = when {
		n == 0 -> "Ainda não dá para baixar: o original está chegando."
		n == 1 && asked == 1 -> "Baixando o original para a galeria…"
		n < asked -> "Baixando $n de $asked para a galeria (os outros ainda estão chegando)…"
		else -> "Baixando $n itens para a galeria…"
	}

	/** The question before saving: as new, or with the original date. The same words as iOS (`SaveQuestion`). */
	data class Question(val title: String, val asNew: String, val asNewHint: String, val original: String, val originalHint: String, val note: String?)

	fun ask(items: List<Media>): Question {
		val ready = items.filter { it.canSave }.ifEmpty { items }
		val n = ready.size
		val videos = ready.count { it.isVideo }
		val photos = n - videos
		val one = n == 1
		return Question(
			title = when {
				one -> if (videos == 1) "Salvar o vídeo na galeria" else "Salvar a foto na galeria"
				videos == 0 -> "Salvar $n fotos na galeria"
				photos == 0 -> "Salvar $n vídeos na galeria"
				else -> "Salvar $n itens na galeria"
			},
			asNew = when {
				one -> if (videos == 1) "Como novo" else "Como nova"
				videos == 0 -> "Como novas"
				else -> "Como novos"
			},
			asNewHint = if (one) "No topo da galeria, como se fosse de agora" else "No topo da galeria, como se fossem de agora",
			original = "Com a data original",
			originalHint = when {
				one -> if (videos == 1) "No dia em que foi gravado" else "No dia em que foi tirada"
				videos == 0 -> "No dia em que foram tiradas"
				photos == 0 -> "No dia em que foram gravados"
				else -> "Cada um no dia em que foi feito"
			},
			note = if (n > 50) "São os originais, cerca de ${size(ready.sumOf { it.sizeBytes })}. Use o Wi-Fi." else null,
		)
	}

	/** "850 MB", "1,2 GB" (decimal, as iOS's file sizes). */
	internal fun size(bytes: Long): String = when {
		bytes >= 1_000_000_000 -> String.format(Locale.forLanguageTag("pt-BR"), "%.1f GB", bytes / 1e9)
		else -> "${maxOf(1, Math.round(bytes / 1e6))} MB"
	}
}
