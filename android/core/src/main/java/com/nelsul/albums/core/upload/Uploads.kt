package com.nelsul.albums.core.upload

import android.app.NotificationChannel
import android.app.NotificationManager
import android.content.Context
import androidx.work.BackoffPolicy
import androidx.work.Constraints
import androidx.work.ExistingWorkPolicy
import androidx.work.NetworkType
import androidx.work.OneTimeWorkRequestBuilder
import androidx.work.OutOfQuotaPolicy
import androidx.work.WorkManager
import androidx.work.workDataOf
import com.nelsul.albums.core.Api
import com.nelsul.albums.core.Http
import com.nelsul.albums.core.Repo
import com.nelsul.albums.core.TokenStore
import kotlinx.coroutines.async
import kotlinx.coroutines.awaitAll
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.withTimeoutOrNull
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.update
import kotlinx.serialization.Serializable
import java.io.File
import java.time.Instant
import java.util.UUID
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicBoolean

/** One photo or video on its way to an album. Saved to disk so uploads survive the app being closed. */
@Serializable
data class UploadJob(
	val id: String,
	val albumId: String,
	/** What we read the file from: the MediaStore original when we may, otherwise the picker's copy. */
	val sourceUri: String,
	/** Stable id of the gallery item, so the same photo isn't queued twice. */
	val assetId: String,
	val name: String = "",
	val mime: String = "",
	val size: Long = 0,
	val isVideo: Boolean = false,
	val takenAt: String? = null,
	val state: State = State.Waiting,
	val mediaId: String? = null,
	val partSize: Long = 0,
	val partCount: Int = 0,
	/** ETag of each part sent, by part number. */
	val etags: Map<Int, String> = emptyMap(),
	val error: String? = null,
	val wifiOnly: Boolean = false,
	/** The low-res preview went to the album (others see the photo while the original travels). */
	val previewSent: Boolean = false,
	/** When it was picked (epoch ms, the same for one pick), and when it finished: "Enviando 2 de 3" counts a pick. */
	val createdAt: Long = 0,
	val doneAt: Long? = null,
	/** Whose upload it is: the session it was picked in (a hash of it) and that person's id. Nobody else's app sends it. */
	val session: String = "",
	val owner: String = "",
) {
	enum class State { Waiting, Uploading, Finishing, Done, Failed }
	val active get() = state == State.Waiting || state == State.Uploading || state == State.Finishing
}

/** All upload jobs, persisted as JSON in the app's files; the workers update them as they go. */
object Uploads {
	const val CHANNEL = "uploads"
	private const val TAG = "upload"
	private lateinit var file: File
	private lateinit var work: WorkManager
	private lateinit var prefs: android.content.SharedPreferences
	private val _jobs = MutableStateFlow<List<UploadJob>>(emptyList())
	val jobs: StateFlow<List<UploadJob>> = _jobs.asStateFlow()
	/** Bytes in flight per job (not saved). */
	private val _sent = MutableStateFlow<Map<String, Long>>(emptyMap())
	val sent: StateFlow<Map<String, Long>> = _sent.asStateFlow()
	/** Bumped when a file reaches the server, so the album can refresh. */
	private val _arrivals = MutableStateFlow(0)
	val arrivals: StateFlow<Int> = _arrivals.asStateFlow()
	/** "Só no Wi-Fi", remembered. Videos and big files wait for an unmetered network. */
	val wifiOnly = MutableStateFlow(false)

	fun init(context: Context) {
		file = File(context.filesDir, "uploads.json")
		work = WorkManager.getInstance(context)
		prefs = context.getSharedPreferences("uploads", Context.MODE_PRIVATE)
		wifiOnly.value = prefs.getBoolean("wifi-only", false)
		// Finished a day ago or more (or before `doneAt` existed): nothing left to show.
		val old = System.currentTimeMillis() - 86_400_000
		_jobs.value = runCatching { Http.json.decodeFromString<List<UploadJob>>(file.readText()) }.getOrDefault(emptyList())
			.filterNot { it.state == UploadJob.State.Done && (it.doneAt ?: 0) < old }
			// Queued by a version that didn't write whose they are: this session's, or nobody's.
			.mapNotNull { j -> if (j.session.isNotEmpty()) j else session().takeIf { it.isNotEmpty() }?.let { j.copy(session = it) } }
		Inbox.init(context)
		sweep()
		context.getSystemService(NotificationManager::class.java)
			.createNotificationChannel(NotificationChannel(CHANNEL, "Envios", NotificationManager.IMPORTANCE_LOW))
	}

	/** Writes go to one background thread, and a burst of changes (every part of every file) is one write. */
	private val writer = Executors.newSingleThreadExecutor { Thread(it, "uploads-save").apply { priority = Thread.MIN_PRIORITY } }
	private val saving = AtomicBoolean(false)

	private fun save() {
		if (!saving.compareAndSet(false, true)) return
		writer.execute {
			saving.set(false)
			runCatching { file.writeText(Http.json.encodeToString(_jobs.value)) }
		}
	}

	/** Deletes the copies of shared files that no upload needs any more (a sent video's at once: it can be 1 GB). */
	private fun sweep() = writer.execute {
		runCatching { Inbox.sweep(_jobs.value.filterNot { it.isVideo && it.state == UploadJob.State.Done }.map { it.sourceUri }) }
	}

	/** A shared file was handed over (or given up on): what no upload took goes. */
	fun sharedDone(files: Collection<File>) { files.forEach(Inbox::release); sweep() }

	private fun session() = Repo.fingerprint(TokenStore.token)

	/** Picked in the session that's signed in now. */
	fun isMine(job: UploadJob) = job.session.isNotEmpty() && job.session == session()

	/**
	 * Who is signed in is known. After an expired session, that person's uploads go on in the new one; another
	 * person's are dropped (the server forgets unfinished ones by itself).
	 */
	fun claim(me: String) {
		val now = session()
		if (now.isEmpty()) return
		val before = _jobs.value
		if (before.all { it.session == now && it.owner.isNotEmpty() }) return
		val gone = before.filter { it.session != now && it.owner != me }
		val back = before.filter { it.session != now && it.owner == me && it.state != UploadJob.State.Done }.mapTo(HashSet()) { it.id }
		val goneIds = gone.mapTo(HashSet()) { it.id }
		gone.forEach { work.cancelUniqueWork(it.id); setSent(it.id, null) }
		synchronized(this) {
			_jobs.update { l ->
				l.filterNot { it.id in goneIds }.map {
					if (it.id in back) it.copy(session = now, state = UploadJob.State.Waiting, error = null) else it.copy(session = now, owner = me)
				}
			}
			save()
		}
		back.forEach(::enqueue)
		sweep()
	}

	/**
	 * Signing out ("Envios em andamento param"): every upload stops and is forgotten, so the next person on this
	 * phone never sends them. Called with the session still open, so the server drops the unfinished ones too.
	 */
	suspend fun signOut() {
		work.cancelAllWorkByTag(TAG)
		val gone = synchronized(this) { _jobs.value.also { _jobs.value = emptyList(); save() } }
		gone.forEach { work.cancelUniqueWork(it.id) }
		_sent.value = emptyMap()
		sweep()
		withTimeoutOrNull(3000) {
			coroutineScope {
				gone.filter { it.state != UploadJob.State.Done }.mapNotNull { it.mediaId }.map { id -> async { runCatching { Api.deleteMedia(id) } } }.awaitAll()
			}
		}
	}

	fun get(id: String) = _jobs.value.firstOrNull { it.id == id }

	@Synchronized
	fun update(id: String, change: (UploadJob) -> UploadJob) {
		_jobs.update { list -> list.map { if (it.id == id) change(it) else it } }
		save()
	}

	fun setSent(id: String, bytes: Long?) = _sent.update { if (bytes == null) it - id else it + (id to bytes) }

	fun arrived() { _arrivals.update { it + 1 }; sweep() }

	fun setWifiOnly(on: Boolean) {
		wifiOnly.value = on
		prefs.edit().putBoolean("wifi-only", on).apply()
	}

	/**
	 * The pick still going for an album: how many of it arrived, out of how many (what finished since the
	 * oldest file on its way was picked; older finished rows don't count: "Enviando 2 de 3" for one photo),
	 * and how many failed. Null when nothing is on its way and nothing failed.
	 */
	data class Batch(val done: Int, val total: Int, val failed: Int) { val sending get() = done < total }

	fun batch(albumId: String, all: List<UploadJob> = _jobs.value): Batch? {
		val mine = all.filter { it.albumId == albumId }
		val failed = mine.count { it.state == UploadJob.State.Failed }
		val active = mine.filter { it.active }
		if (active.isEmpty()) return if (failed > 0) Batch(0, 0, failed) else null
		val since = active.minOf { it.createdAt }
		val done = mine.count { it.state == UploadJob.State.Done && it.createdAt >= since }
		return Batch(done, done + active.size, failed)
	}

	/**
	 * Finished uploads whose photo the album now has ready from the server: their rows can go, once their
	 * whole pick is done (so "Enviando 2 de 3" never goes back to "0 de 1").
	 */
	fun forgetArrived(ready: Set<String>) {
		val going = _jobs.value.filter { it.active }.mapTo(HashSet()) { it.albumId to it.createdAt }
		fun gone(j: UploadJob) = j.state == UploadJob.State.Done && j.mediaId in ready && (j.albumId to j.createdAt) !in going
		if (_jobs.value.none(::gone)) return
		synchronized(this) { _jobs.update { l -> l.filterNot(::gone) }; save() }
		sweep()
	}

	/** Queues picked files for an album. The same gallery item already on its way is skipped. */
	fun add(albumId: String, picked: List<PickedMedia>) {
		val wifi = wifiOnly.value
		val now = System.currentTimeMillis()
		val fresh = picked.filter { p -> _jobs.value.none { it.albumId == albumId && it.assetId == p.assetId && it.state != UploadJob.State.Failed } }
			.map { p ->
				UploadJob(
					id = UUID.randomUUID().toString(), albumId = albumId, sourceUri = p.sourceUri.toString(), assetId = p.assetId,
					name = p.name, mime = p.mime, size = p.size, isVideo = p.isVideo, takenAt = p.takenAt?.let(Instant::toString),
					wifiOnly = wifi, createdAt = now, session = session(), owner = Repo.me.value?.id.orEmpty(),
				)
			}
		if (fresh.isEmpty()) return
		synchronized(this) {
			_jobs.update { it + fresh }
			save()
		}
		fresh.forEach { enqueue(it.id) }
	}

	fun retry(id: String) {
		update(id) { it.copy(state = UploadJob.State.Waiting, error = null) }
		enqueue(id)
	}

	/** Stops an upload and forgets it (the server cancels unfinished uploads by itself after 3 days). */
	fun cancel(id: String) {
		val job = get(id) ?: return
		work.cancelUniqueWork(id)
		synchronized(this) { _jobs.update { it.filterNot { j -> j.id == id } }; save() }
		setSent(id, null)
		sweep()
		if (job.mediaId != null && job.state != UploadJob.State.Done) UploadWorker.cancelOnServer(job.mediaId)
	}

	/** The album was deleted: stop and forget its uploads (the server already dropped them). */
	fun dropAlbum(albumId: String) {
		val gone = _jobs.value.filter { it.albumId == albumId }
		if (gone.isEmpty()) return
		gone.forEach { work.cancelUniqueWork(it.id); setSent(it.id, null) }
		synchronized(this) { _jobs.update { it.filterNot { j -> j.albumId == albumId } }; save() }
		sweep()
	}

	fun clearFinished() {
		synchronized(this) { _jobs.update { it.filterNot { j -> j.state == UploadJob.State.Done } }; save() }
		sweep()
	}

	/** One unique work per file; WorkManager keeps it across restarts and retries when the network returns. */
	fun enqueue(id: String) {
		val job = get(id) ?: return
		val req = OneTimeWorkRequestBuilder<UploadWorker>()
			.setInputData(workDataOf(UploadWorker.JOB to id))
			.setConstraints(Constraints.Builder().setRequiredNetworkType(if (job.wifiOnly) NetworkType.UNMETERED else NetworkType.CONNECTED).build())
			.setBackoffCriteria(BackoffPolicy.EXPONENTIAL, 15, TimeUnit.SECONDS)
			.apply { if (!job.wifiOnly) setExpedited(OutOfQuotaPolicy.RUN_AS_NON_EXPEDITED_WORK_REQUEST) }
			.addTag(TAG)
			.build()
		work.enqueueUniqueWork(id, ExistingWorkPolicy.REPLACE, req)
	}
}
