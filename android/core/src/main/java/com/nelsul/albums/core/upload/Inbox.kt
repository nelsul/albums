package com.nelsul.albums.core.upload

import android.content.Context
import java.io.File
import java.util.UUID
import java.util.concurrent.ConcurrentHashMap

/**
 * Copies of files shared from other apps (`files/inbox`): the share only lends them, so they are copied here and
 * uploaded from here. Each copy sits in a folder of its own, under its own name (the name the album shows), and
 * goes once no upload needs it ([sweep]).
 */
object Inbox {
	private var dir: File? = null
	private var authority = ""
	/** Being copied, or copied and waiting for the album to be picked: no upload points to them yet. */
	private val held: MutableSet<String> = ConcurrentHashMap.newKeySet()

	fun init(context: Context) {
		dir = File(context.filesDir, "inbox")
		authority = "${context.packageName}.files"
	}

	/** Where to copy a shared file called [name]. Kept until [release]. */
	fun newFile(name: String): File {
		val id = UUID.randomUUID().toString()
		held += id
		return File(File(dir, id).apply { mkdirs() }, name)
	}

	/** The copy belongs to an upload now, or nobody wants it: the next [sweep] decides. */
	fun release(file: File) { file.parentFile?.name?.let { held -= it } }

	/** Is this one of our copies? */
	fun owns(uri: String) = entryOf(authority, uri) != null

	/** Deletes every copy that no upload in [uris] reads from. */
	fun sweep(uris: Collection<String>) {
		val used = uris.mapNotNullTo(HashSet()) { entryOf(authority, it) }
		dir?.listFiles()?.forEach { if (it.name !in used && it.name !in held) it.deleteRecursively() }
	}

	/** The file or folder right inside the inbox that a FileProvider address points into, or null for any other address. */
	internal fun entryOf(authority: String, uri: String): String? {
		val root = "content://$authority/inbox/"
		return if (uri.startsWith(root)) uri.removePrefix(root).substringBefore('/').ifEmpty { null } else null
	}

	/** A shared file's own name, safe to write to disk, ending in [ext] when it has no ending of its own. */
	fun safeName(shown: String?, ext: String): String {
		val name = shown.orEmpty().substringAfterLast('/').substringAfterLast('\\').filterNot { it.isISOControl() || it in ":*?\"<>|" }.trim().trimStart('.')
		val end = name.substringAfterLast('.', "").takeIf { it.length in 2..5 && it.all(Char::isLetterOrDigit) }
		val base = (if (end != null) name.dropLast(end.length + 1) else name).take(80).trim().ifEmpty { "arquivo" }
		return "$base.${end ?: ext}"
	}
}
