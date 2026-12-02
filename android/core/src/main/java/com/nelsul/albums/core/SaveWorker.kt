package com.nelsul.albums.core

import android.app.Notification
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.ContentValues
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.net.Uri
import android.os.ParcelFileDescriptor
import android.provider.MediaStore
import android.util.Log
import androidx.core.app.NotificationCompat
import androidx.exifinterface.media.ExifInterface
import androidx.work.CoroutineWorker
import androidx.work.ForegroundInfo
import androidx.work.WorkerParameters
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import okhttp3.Request
import java.io.FileInputStream
import java.io.FileOutputStream
import java.io.IOException
import java.time.ZonedDateTime

/**
 * Saves one original "como nova": downloads it into a hidden (pending) gallery entry in DCIM/Albums, writes
 * today's date over the dates inside the file ([FreshDates]), then shows it, so the gallery reads it as just
 * taken and puts it on top. The file is otherwise the one that was sent. Workers of one batch run one after
 * the other, oldest first, so the newest ends on top as in the album.
 */
class SaveWorker(context: Context, params: WorkerParameters) : CoroutineWorker(context, params) {
	companion object {
		const val URL = "url"
		const val NAME = "name"
		const val MIME = "mime"
		const val VIDEO = "video"
		private const val MAX_ATTEMPTS = 5
		private const val DONE_ID = 0x5A7ED
		private val PHOTO_DATES = listOf(ExifInterface.TAG_DATETIME_ORIGINAL, ExifInterface.TAG_DATETIME_DIGITIZED, ExifInterface.TAG_DATETIME)
		private val PHOTO_OFFSETS = listOf(ExifInterface.TAG_OFFSET_TIME_ORIGINAL, ExifInterface.TAG_OFFSET_TIME_DIGITIZED, ExifInterface.TAG_OFFSET_TIME)
	}

	private val name get() = inputData.getString(NAME) ?: "arquivo"

	override suspend fun getForegroundInfo(): ForegroundInfo = foreground(-1)

	private fun foreground(pct: Int): ForegroundInfo {
		val n: Notification = NotificationCompat.Builder(applicationContext, Saver.CHANNEL)
			.setSmallIcon(R.drawable.ic_download)
			.setContentTitle("Salvando na galeria")
			.setContentText(name)
			.setProgress(100, pct.coerceAtLeast(0), pct < 0)
			.setOngoing(true)
			.setSilent(true)
			.build()
		return ForegroundInfo(id.hashCode(), n, ServiceInfo.FOREGROUND_SERVICE_TYPE_DATA_SYNC)
	}

	override suspend fun doWork(): Result = withContext(Dispatchers.IO) {
		val url = inputData.getString(URL) ?: return@withContext Result.success()
		val video = inputData.getBoolean(VIDEO, false)
		runCatching { setForeground(foreground(-1)) }
		val resolver = applicationContext.contentResolver
		val collection = if (video) MediaStore.Video.Media.getContentUri(MediaStore.VOLUME_EXTERNAL_PRIMARY)
			else MediaStore.Images.Media.getContentUri(MediaStore.VOLUME_EXTERNAL_PRIMARY)
		val mime = inputData.getString(MIME).orEmpty()
		val values = ContentValues().apply {
			put(MediaStore.MediaColumns.DISPLAY_NAME, name)
			if (mime.startsWith(if (video) "video/" else "image/")) put(MediaStore.MediaColumns.MIME_TYPE, mime)
			put(MediaStore.MediaColumns.RELATIVE_PATH, "DCIM/Albums")
			put(MediaStore.MediaColumns.IS_PENDING, 1)
		}
		val item = try { resolver.insert(collection, values) } catch (e: Exception) { null }
			?: return@withContext done(null, "Não deu para salvar $name na galeria.")
		try {
			download(url, item)
			resolver.openFileDescriptor(item, "rw")?.use { patch(it, video) }
			resolver.update(item, ContentValues().apply { put(MediaStore.MediaColumns.IS_PENDING, 0) }, null, null)
			done(item, null)
		} catch (e: Exception) {
			Log.w("Save", "not saved: ${e.javaClass.simpleName}", e)
			runCatching { resolver.delete(item, null, null) }
			val gone = e is HttpGone
			if (!gone && e is IOException && runAttemptCount + 1 < MAX_ATTEMPTS) Result.retry()
			else done(null, if (gone) "O link de $name venceu. Abra o álbum e salve de novo." else "Não deu para salvar $name na galeria.")
		}
	}

	private class HttpGone : IOException()

	/** Streams the original (a signed link: no token goes with it) into the gallery entry. */
	private suspend fun download(url: String, item: Uri) {
		Http.client.newCall(Request.Builder().url(url).build()).execute().use { r ->
			if (r.code == 403 || r.code == 404) throw HttpGone()
			if (!r.isSuccessful) throw IOException("http ${r.code}")
			val body = r.body
			val total = body.contentLength()
			applicationContext.contentResolver.openOutputStream(item, "w")!!.use { out ->
				body.byteStream().use { input ->
					val buf = ByteArray(256 * 1024)
					var got = 0L
					var shown = -1
					while (true) {
						val n = input.read(buf)
						if (n < 0) break
						out.write(buf, 0, n)
						got += n
						val pct = if (total > 0) (got * 100 / total).toInt() else -1
						if (total > 8 * 1024 * 1024 && pct >= shown + 5) { shown = pct; runCatching { setForeground(foreground(pct)) } }
					}
				}
			}
		}
	}

	/** Today's date over the old one, in place. A file whose dates can't be found is saved as it is. */
	private fun patch(pfd: ParcelFileDescriptor, video: Boolean) {
		val now = ZonedDateTime.now()
		// Streams made from a descriptor don't own it (closing them leaves it open): pfd closes it, once.
		val io = FreshDates.Io(FileInputStream(pfd.fileDescriptor).channel, FileOutputStream(pfd.fileDescriptor).channel)
		if (video) { FreshDates.patchVideo(io, now); return }
		val exif = runCatching { ExifInterface(pfd.fileDescriptor) }.getOrNull() ?: return
		// Each tag's old value and the new one, same length (only well-formed dates and offsets are touched).
		val swaps = HashMap<String, Pair<String, String>>()
		for (tag in PHOTO_DATES) exif.getAttribute(tag)?.takeIf { FreshDates.isExifDate(it.toByteArray()) }?.let { swaps[tag] = it to FreshDates.exifDate(now) }
		for (tag in PHOTO_OFFSETS) exif.getAttribute(tag)?.takeIf { FreshDates.isExifOffset(it.toByteArray()) }?.let { swaps[tag] = it to FreshDates.exifOffset(now) }
		// JPEG, PNG, WebP: ExifInterface says where each value is.
		val left = swaps.filter { (tag, swap) ->
			val range = runCatching { exif.getAttributeRange(tag) }.getOrNull()
			val (old, fresh) = swap
			if (range == null || range[0] < 0 || range[1] < old.length || !io.read(range[0], old.length).contentEquals(old.toByteArray())) true
			else { io.write(range[0], fresh.toByteArray()); false }
		}
		if (left.isEmpty()) return
		// HEIC: its ranges come out wrong, so the values are found inside the EXIF block the decoder points to.
		val block = runCatching {
			android.media.MediaMetadataRetriever().run {
				try {
					setDataSource(pfd.fileDescriptor)
					extractMetadata(android.media.MediaMetadataRetriever.METADATA_KEY_EXIF_OFFSET)?.toLong() to
						extractMetadata(android.media.MediaMetadataRetriever.METADATA_KEY_EXIF_LENGTH)?.toInt()
				} finally { release() }
			}
		}.getOrNull()
		val (start, length) = block ?: return
		if (start == null || length == null || start < 0 || length !in 1..(1 shl 20)) return
		FreshDates.patchStrings(io, start, length, left.values.toMap())
	}

	/** One notification for the batch, the last one saved (tap: open it) or what went wrong. Never a failed job: the rest of the batch goes on. */
	private fun done(item: Uri?, error: String?): Result {
		val nm = applicationContext.getSystemService(NotificationManager::class.java)
		val open = item?.let {
			val view = Intent(Intent.ACTION_VIEW).setDataAndType(it, inputData.getString(MIME)?.ifEmpty { null } ?: if (inputData.getBoolean(VIDEO, false)) "video/*" else "image/*")
				.addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_ACTIVITY_NEW_TASK)
			PendingIntent.getActivity(applicationContext, DONE_ID, view, PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
		}
		runCatching {
			nm.notify(DONE_ID, NotificationCompat.Builder(applicationContext, Saver.CHANNEL)
				.setSmallIcon(R.drawable.ic_download)
				.setContentTitle(error?.let { "Não salvo" } ?: "Salvo na galeria")
				.setContentText(error ?: name)
				.setAutoCancel(true)
				.setContentIntent(open)
				.build())
		}
		return Result.success()
	}
}
