package com.nelsul.albums.core.upload

import android.app.Notification
import android.content.Context
import android.content.pm.ServiceInfo
import android.net.Uri
import android.util.Log
import androidx.core.app.NotificationCompat
import androidx.work.CoroutineWorker
import androidx.work.ForegroundInfo
import androidx.work.WorkerParameters
import com.nelsul.albums.core.Api
import com.nelsul.albums.core.ApiError
import com.nelsul.albums.core.Http
import com.nelsul.albums.core.Media
import com.nelsul.albums.core.R
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import okhttp3.MediaType
import okhttp3.MediaType.Companion.toMediaType
import okhttp3.RequestBody.Companion.toRequestBody
import android.graphics.Bitmap
import java.io.ByteArrayOutputStream
import okhttp3.Request
import okhttp3.RequestBody
import okio.BufferedSink
import java.io.IOException
import java.io.InputStream

/**
 * Sends one original straight to the bucket with the multipart flow of api/API.md: start, then each part
 * (16 MiB, read from the gallery file, no copy on disk), then complete. Progress is saved after every part,
 * so a retry (network back, app reopened, phone restarted) only sends what's missing.
 */
class UploadWorker(context: Context, params: WorkerParameters) : CoroutineWorker(context, params) {
	companion object {
		const val JOB = "job"
		private const val MAX_ATTEMPTS = 8
		private const val EXPIRED = "Sua sessão expirou. Entre de novo e toque em “Tentar de novo”."
		private val scope = CoroutineScope(SupervisorJob() + Dispatchers.IO)
		fun cancelOnServer(mediaId: String) { scope.launch { runCatching { Api.deleteMedia(mediaId) } } }
	}

	@Serializable private data class Start(
		val filename: String,
		@SerialName("content_type") val contentType: String,
		val size: Long,
		@SerialName("taken_at") val takenAt: String? = null,
	)
	@Serializable private data class Started(val media: Media, @SerialName("part_size") val partSize: Long, @SerialName("part_count") val partCount: Int)
	@Serializable private data class Parts(val parts: List<Int>)
	@Serializable private data class PartUrl(val number: Int, val url: String)
	@Serializable private data class PartUrls(val parts: List<PartUrl>)
	@Serializable private data class Complete(val etags: List<String>)

	override suspend fun getForegroundInfo(): ForegroundInfo = foreground(0)

	private fun foreground(pct: Int): ForegroundInfo {
		val job = Uploads.get(inputData.getString(JOB) ?: "")
		val n: Notification = NotificationCompat.Builder(applicationContext, Uploads.CHANNEL)
			.setSmallIcon(R.drawable.ic_upload)
			.setContentTitle("Enviando ${job?.name?.ifEmpty { null } ?: "arquivo"}")
			.setProgress(100, pct, pct == 0)
			.setOngoing(true)
			.setSilent(true)
			.build()
		return ForegroundInfo(job?.id?.hashCode() ?: 1, n, ServiceInfo.FOREGROUND_SERVICE_TYPE_DATA_SYNC)
	}

	override suspend fun doWork(): Result = withContext(Dispatchers.IO) {
		val id = inputData.getString(JOB) ?: return@withContext Result.failure()
		val job = Uploads.get(id) ?: return@withContext Result.failure()
		if (job.state == UploadJob.State.Done) return@withContext Result.success()
		if (!Uploads.isMine(job)) return@withContext fail(id, EXPIRED)
		// Big files: a progress notification, and Android keeps us running.
		if (job.size > 8 * 1024 * 1024) runCatching { setForeground(foreground(0)) }
		try {
			run(id)
			Result.success()
		} catch (e: ApiError) {
			Uploads.setSent(id, null)
			when {
				e.status == 0 || e.status >= 500 -> retryOrFail(id, "Conexão instável. Toque em “Tentar de novo”.")
				e.status == 401 -> fail(id, EXPIRED)
				e.status == 409 -> { finished(id); Result.success() } // the server already has it
				else -> fail(id, e.message)
			}
		} catch (e: IOException) {
			Log.w("Upload", "part failed: ${e.message}")
			Uploads.setSent(id, null)
			if (isStopped) Result.retry() else retryOrFail(id, "Conexão instável. Toque em “Tentar de novo”.")
		} catch (e: NotMine) {
			Uploads.setSent(id, null)
			fail(id, EXPIRED)
		} catch (e: SecurityException) {
			fail(id, "O app perdeu o acesso a este arquivo. Escolha de novo.")
		}
	}

	private fun retryOrFail(id: String, message: String) =
		if (runAttemptCount + 1 >= MAX_ATTEMPTS) fail(id, message) else Result.retry()

	private fun fail(id: String, message: String): Result {
		Uploads.update(id) { it.copy(state = UploadJob.State.Failed, error = message) }
		return Result.failure()
	}

	/** The upload was cancelled, or its person signed out, while it was on its way. */
	private class NotMine : Exception()

	/** The job as it is now, if it's still wanted and still this session's: asked before every request. */
	private suspend fun still(id: String): UploadJob {
		currentCoroutineContext().ensureActive()
		return Uploads.get(id)?.takeIf(Uploads::isMine) ?: throw NotMine()
	}

	private suspend fun run(id: String) {
		var job = still(id)
		if (job.mediaId == null) {
			val started: Started = Api.post("/api/albums/${job.albumId}/media", Start(job.name, job.mime, job.size, job.takenAt))
			Uploads.update(id) { it.copy(mediaId = started.media.id, partSize = started.partSize, partCount = started.partCount, state = UploadJob.State.Uploading) }
			job = still(id)
		} else Uploads.update(id) { it.copy(state = UploadJob.State.Uploading, error = null) }

		// First a ~480 px preview, so the album shows the photo to everyone at once (as Apple Photos does)
		// while the original travels. Best effort: without it, the photo shows once it's processed.
		if (!job.previewSent) {
			preview(Uri.parse(job.sourceUri), job.isVideo)?.let { jpeg ->
				runCatching {
					Http.execute(Http.request(Api.base, "PUT", "/api/media/${job.mediaId}/preview", body = jpeg.toRequestBody("image/jpeg".toMediaType())))
				}.onSuccess { Uploads.update(id) { it.copy(previewSent = true) } }
					.onFailure { Log.w("Upload", "preview not sent: ${it.message}") }
			}
		}

		val missing = (1..job.partCount).filter { it !in job.etags }
		var urls = emptyMap<Int, String>()
		for (n in missing) {
			val done = still(id).etags.size * job.partSize
			if (n !in urls) urls = Api.post<Parts, PartUrls>("/api/media/${job.mediaId}/parts", Parts(missing.filter { it >= n }.take(100)))
				.parts.associate { it.number to it.url }
			val start = (n - 1) * job.partSize
			val length = minOf(job.partSize, job.size - start)
			val etag = putPart(urls.getValue(n), Uri.parse(job.sourceUri), start, length) { bytes -> Uploads.setSent(id, minOf(job.size, done + bytes)) }
			Uploads.update(id) { it.copy(etags = it.etags + (n to etag)) }
			if (job.size > 8 * 1024 * 1024) runCatching { setForeground(foreground(((done + length) * 100 / job.size).toInt())) }
		}

		Uploads.update(id) { it.copy(state = UploadJob.State.Finishing) }
		val etags = still(id).etags.toSortedMap().values.toList()
		try {
			Api.post<Complete, Media>("/api/media/${job.mediaId}/complete", Complete(etags))
		} catch (e: ApiError) {
			if (e.status == 400) {
				// The parts didn't add up (the file changed, or a part was lost): start over from scratch.
				Uploads.update(id) { it.copy(mediaId = null, etags = emptyMap(), partCount = 0, partSize = 0) }
			}
			throw e
		}
		finished(id)
	}

	private fun finished(id: String) {
		Uploads.update(id) { it.copy(state = UploadJob.State.Done, error = null, etags = emptyMap(), doneAt = System.currentTimeMillis()) }
		Uploads.setSent(id, null)
		Uploads.arrived()
	}

	/** A ~480 px JPEG of the photo (or the video's frame), upright. */
	private fun preview(uri: Uri, isVideo: Boolean): ByteArray? = runCatching {
		val bitmap = LocalThumbs.load(applicationContext, uri, isVideo, 480) ?: return null
		ByteArrayOutputStream().also { bitmap.compress(Bitmap.CompressFormat.JPEG, 72, it) }.toByteArray()
	}.onFailure { Log.w("Upload", "no preview: ${it.message}") }.getOrNull()

	/** PUTs one part, read straight from the gallery file, and returns the bucket's ETag. */
	private fun putPart(url: String, source: Uri, start: Long, length: Long, progress: (Long) -> Unit): String {
		val body = object : RequestBody() {
			override fun contentType(): MediaType? = null
			override fun contentLength() = length
			override fun writeTo(sink: BufferedSink) {
				applicationContext.contentResolver.openInputStream(source)!!.use { input ->
					input.skipFully(start)
					val buf = ByteArray(64 * 1024)
					var left = length
					var sent = 0L
					while (left > 0) {
						if (isStopped) throw IOException("stopped")
						val r = input.read(buf, 0, minOf(buf.size.toLong(), left).toInt())
						if (r < 0) throw IOException("O arquivo mudou durante o envio.")
						sink.write(buf, 0, r)
						left -= r
						sent += r
						progress(sent)
					}
				}
			}
		}
		Http.client.newCall(Request.Builder().url(url).put(body).build()).execute().use { r ->
			if (!r.isSuccessful) throw if (r.code == 403 || r.code >= 500) IOException("bucket ${r.code}") else ApiError(r.code, "O servidor de arquivos recusou (${r.code}).")
			return r.header("ETag") ?: throw IOException("sem ETag")
		}
	}

	private fun InputStream.skipFully(n: Long) {
		var left = n
		while (left > 0) {
			val s = skip(left)
			if (s <= 0) { if (read() < 0) throw IOException("Arquivo menor que o esperado."); left-- } else left -= s
		}
	}
}
