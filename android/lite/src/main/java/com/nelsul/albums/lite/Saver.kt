package com.nelsul.albums.lite

import android.app.DownloadManager
import android.content.Context
import android.net.Uri
import android.os.Environment
import com.nelsul.albums.core.Media

/**
 * Saves originals, as they were sent (HEIC, 4K video), to the phone's gallery, in DCIM/Albums.
 * The system's download manager does it: it goes on with the app closed, shows its progress in a
 * notification and needs no storage permission on Android 10+. The links are signed, so no token is sent.
 */
object Saver {
	/** Queues the ones that can be saved; returns how many. */
	fun save(ctx: Context, items: List<Media>): Int {
		val dm = ctx.getSystemService(DownloadManager::class.java) ?: return 0
		val ready = items.filter { it.canSave }
		for (m in ready) {
			val req = DownloadManager.Request(Uri.parse(m.url))
				.setTitle(m.saveName)
				.setDescription("Albums")
				.setNotificationVisibility(DownloadManager.Request.VISIBILITY_VISIBLE_NOTIFY_COMPLETED)
				.setDestinationInExternalPublicDir(Environment.DIRECTORY_DCIM, "Albums/${m.saveName}")
			if (m.contentType.isNotEmpty()) req.setMimeType(m.contentType)
			runCatching { dm.enqueue(req) }
		}
		return ready.size
	}

	/** What to tell after queueing [n] of [asked]. */
	fun message(n: Int, asked: Int) = when {
		n == 0 -> "Ainda não dá para baixar: o original está chegando."
		n == 1 && asked == 1 -> "Baixando o original para a galeria…"
		n < asked -> "Baixando $n de $asked para a galeria (os outros ainda estão chegando)…"
		else -> "Baixando $n itens para a galeria…"
	}
}
