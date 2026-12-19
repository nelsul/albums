package com.nelsul.albums.core

import android.content.Context
import android.content.SharedPreferences
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import kotlinx.serialization.builtins.ListSerializer
import java.io.File
import java.util.concurrent.ConcurrentHashMap
import java.util.zip.GZIPInputStream
import java.util.zip.GZIPOutputStream

/**
 * The pictures kept on this phone for good, the same as iOS's `KeptPhotos`. What the app downloads to
 * show (a tile's thumbnail, a photo's full-screen version) used to sit only in a cache: the system may
 * empty it, and past 600 MB the oldest go. In an album that keeps its photos, those same files go to a
 * folder that only the person empties (Perfil › Armazenamento), so a photo seen once opens at once from
 * then on, with no network. Videos aren't kept, only their thumbnail. The album's list of photos is
 * kept with them, so the album itself opens without the network.
 *
 * This is the folder and its rules; the app's picture loader looks here first and moves in what it
 * downloads (`KeptInterceptor` in `:full`).
 */
object KeptPhotos {
	private const val DEFAULT = "keepPhotos"
	private const val CHOICE = "album."
	/** No "-" in the name: [prune] takes it for no photo's file and leaves it. */
	private const val FEED = "feed"

	/**
	 * Only the thumbnail and a photo's full-screen version are kept: not a video's poster or the video,
	 * not the preview sent while a photo uploads.
	 */
	private val keptFiles = setOf("thumb.webp", "display.webp")
	private val idShape = Regex("^[A-Za-z0-9-]{1,64}$")

	private var root: File? = null
	private var prefs: SharedPreferences? = null
	/** Every write and removal, one after the other: a removal never runs before a write asked earlier. */
	private val disk = Dispatchers.IO.limitedParallelism(1)
	private val scope = CoroutineScope(SupervisorJob() + disk)

	/** New albums, and those the person never chose for, follow this. */
	@Volatile var keepByDefault = true
		private set
	/** Albums the person chose one by one: kept or not, whatever the default says. */
	private val choices = ConcurrentHashMap<String, Boolean>()
	/** Whether a file is here, asked once per file (the loader asks for every tile it draws). */
	private val here = ConcurrentHashMap<String, Boolean>()
	/** Pictures already looked for in the cache to move in: once each. */
	private val tried: MutableSet<String> = ConcurrentHashMap.newKeySet()

	fun init(context: Context) {
		// Not in the backups: every file can be downloaded again.
		root = File(context.noBackupFilesDir, "Kept").apply { mkdirs() }
		val p = context.getSharedPreferences("kept", 0).also { prefs = it }
		keepByDefault = p.getBoolean(DEFAULT, true)
		choices.clear()
		p.all.forEach { (k, v) -> if (k.startsWith(CHOICE) && v is Boolean) choices[k.removePrefix(CHOICE)] = v }
	}

	/** For tests: the folder, without a phone. */
	internal fun use(folder: File) { root = folder; keepByDefault = true; choices.clear(); forgetWhatIsHere() }

	// Which albums keep their photos

	fun keeps(albumId: String): Boolean = choices[albumId] ?: keepByDefault

	/** Turning it off removes what's kept of every album that followed it. */
	suspend fun setKeepByDefault(on: Boolean) {
		keepByDefault = on
		prefs?.edit()?.putBoolean(DEFAULT, on)?.apply()
		if (!on) remove { choices[it] != true }
	}

	/** Turning it off removes what's kept of the album. */
	suspend fun setKeeps(albumId: String, on: Boolean) {
		// The same as the default is no choice: the album goes back to following it.
		if (on == keepByDefault) { choices.remove(albumId); prefs?.edit()?.remove(CHOICE + albumId)?.apply() }
		else { choices[albumId] = on; prefs?.edit()?.putBoolean(CHOICE + albumId, on)?.apply() }
		if (!on) remove { it == albumId }
	}

	// What's kept

	/** Bytes on disk per album. */
	suspend fun usage(): Map<String, Long> = withContext(disk) {
		root?.listFiles().orEmpty().filter { it.isDirectory }.mapNotNull { album ->
			val bytes = album.listFiles().orEmpty().sumOf { it.length() }
			if (bytes > 0) album.name to bytes else null
		}.toMap()
	}

	/** Removes what's kept of the albums [which] picks (all of them by default). Their choices stay. */
	suspend fun remove(which: (String) -> Boolean = { true }) = withContext(disk) {
		root?.listFiles().orEmpty().filter { it.isDirectory && which(it.name) }.forEach { it.deleteRecursively() }
		forgetWhatIsHere()
	}

	/** A photo deleted from its album leaves this phone too. */
	fun remove(mediaId: String, albumId: String) {
		val dir = folder(albumId) ?: return
		scope.launch {
			keptFiles.forEach { File(dir, "$mediaId-$it").delete() }
			forgetWhatIsHere()
		}
	}

	/** After an album's whole feed loaded: what's kept of photos no longer in it goes. */
	fun prune(albumId: String, keeping: Set<String>) {
		val dir = folder(albumId) ?: return
		scope.launch {
			var gone = false
			dir.listFiles().orEmpty().forEach { f ->
				val dash = f.name.lastIndexOf('-')
				if (dash > 0 && f.name.substring(0, dash) !in keeping) { f.delete(); gone = true }
			}
			if (gone) forgetWhatIsHere()
		}
	}

	/** After the albums loaded: what's kept of albums the person is no longer in goes. */
	fun pruneAlbums(keeping: Set<String>) { scope.launch { remove { it !in keeping } } }

	private fun forgetWhatIsHere() { here.clear(); tried.clear() }

	private fun folder(albumId: String): File? = root?.takeIf { idShape.matches(albumId) }?.let { File(it, albumId) }

	// The album's list of photos

	/**
	 * The album's list as it last loaded, in its folder (so it's removed with what's kept): the album
	 * opens with it at once, before the server answers, and it's all there is without the network. Only
	 * for an album that keeps its photos. Packed: the addresses repeat a lot.
	 */
	fun saveFeed(items: List<Media>, albumId: String) {
		if (!keeps(albumId)) return
		val dir = folder(albumId) ?: return
		scope.launch {
			if (!keeps(albumId)) return@launch
			runCatching {
				dir.mkdirs()
				val tmp = File(dir, "$FEED.tmp")
				GZIPOutputStream(tmp.outputStream()).use { it.write(Http.json.encodeToString(ListSerializer(Media.serializer()), items).toByteArray()) }
				tmp.renameTo(File(dir, FEED))
			}
		}
	}

	suspend fun savedFeed(albumId: String): List<Media>? {
		if (!keeps(albumId)) return null
		val dir = folder(albumId) ?: return null
		return withContext(disk) {
			runCatching {
				val json = GZIPInputStream(File(dir, FEED).inputStream()).use { it.readBytes().decodeToString() }
				Http.json.decodeFromString(ListSerializer(Media.serializer()), json)
			}.getOrNull()
		}
	}

	// For the picture loader

	/** Where a picture is kept: its album's folder, named by the photo. */
	class Spot(val album: String, val file: File)

	/**
	 * The address is `…/derived/<album>/<photo>/<file>` (the server's `derivedBase`). An address that
	 * isn't shaped like that isn't kept: it goes to the cache, as before.
	 */
	fun spot(url: String): Spot? {
		val key = url.substringBefore('?')
		val mark = key.indexOf("/derived/")
		if (mark < 0) return null
		val parts = key.substring(mark + "/derived/".length).split('/')
		if (parts.size != 3 || !idShape.matches(parts[0]) || !idShape.matches(parts[1]) || parts[2] !in keptFiles) return null
		val dir = folder(parts[0]) ?: return null
		return Spot(parts[0], File(dir, "${parts[1]}-${parts[2]}"))
	}

	/** The picture's file, if it's kept on this phone. */
	fun kept(spot: Spot): File? = spot.file.takeIf { here.getOrPut(it.path) { it.exists() } }

	/** A kept file that couldn't be read (gone, or cut short): it's downloaded again. */
	fun broken(spot: Spot) {
		here[spot.file.path] = false
		scope.launch { spot.file.delete() }
	}

	/**
	 * Moves a downloaded picture in, once per picture: [copy] writes it to the file it's given. Nothing
	 * if the album stopped keeping its photos meanwhile.
	 */
	fun adopt(spot: Spot, copy: (File) -> Boolean) {
		if (!tried.add(spot.file.path)) return
		scope.launch {
			if (!keeps(spot.album)) return@launch
			runCatching {
				spot.file.parentFile?.mkdirs()
				val tmp = File(spot.file.path + ".tmp")
				if (copy(tmp) && tmp.renameTo(spot.file)) here[spot.file.path] = true else tmp.delete()
			}
		}
	}
}
