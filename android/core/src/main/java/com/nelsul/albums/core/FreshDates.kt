package com.nelsul.albums.core

import java.nio.ByteBuffer
import java.nio.channels.FileChannel
import java.time.ZonedDateTime
import java.time.format.DateTimeFormatter

/**
 * Saving "como novas": the gallery (MediaStore, Google Photos) orders by the date inside the file, which apps
 * can't override, so the saved copy gets today's date written over the old one. Only dates change, each in
 * place with the same number of bytes: the picture, the sound and every other tag stay as they were sent.
 *
 * Videos (MP4, MOV) are walked here: the `mvhd`, `tkhd` and `mdhd` times, and iPhone's
 * `com.apple.quicktime.creationdate`. Photos go through ExifInterface's ranges (see [SaveWorker]) with
 * [exifDate] and [exifOffset].
 */
object FreshDates {
	/** Reads and writes at a position, so the same file can be patched through a content URI's descriptor. */
	class Io(private val read: FileChannel, private val write: FileChannel) {
		fun size(): Long = read.size()
		fun read(pos: Long, n: Int): ByteArray {
			val buf = ByteBuffer.allocate(n)
			while (buf.hasRemaining()) if (read.read(buf, pos + buf.position()) < 0) break
			return buf.array().copyOf(buf.position())
		}
		fun write(pos: Long, bytes: ByteArray) {
			val buf = ByteBuffer.wrap(bytes)
			while (buf.hasRemaining()) write.write(buf, pos + buf.position())
		}
	}

	/** EXIF's local time, "2026:12:01 18:30:05". */
	fun exifDate(now: ZonedDateTime): String = now.format(DateTimeFormatter.ofPattern("yyyy:MM:dd HH:mm:ss"))
	/** EXIF's offset, "-03:00". */
	fun exifOffset(now: ZonedDateTime): String = now.format(DateTimeFormatter.ofPattern("xxx"))
	fun isExifDate(b: ByteArray) = String(b, Charsets.US_ASCII).matches(Regex("""\d{4}:\d{2}:\d{2} \d{2}:\d{2}:\d{2}"""))
	fun isExifOffset(b: ByteArray) = String(b, Charsets.US_ASCII).matches(Regex("""[+-]\d{2}:\d{2}"""))

	/**
	 * Writes each new string over the old one wherever the old one sits as an EXIF value (NUL-terminated)
	 * between [start] and [start] + [length]; returns how many it changed. For HEIC, whose EXIF block
	 * ExifInterface finds but gives no usable offsets in.
	 */
	fun patchStrings(io: Io, start: Long, length: Int, swaps: Map<String, String>): Int {
		val block = io.read(start, length)
		var changed = 0
		for ((old, fresh) in swaps) {
			if (old.length != fresh.length || old.isEmpty()) continue
			val needle = old.toByteArray(Charsets.US_ASCII) + 0
			var i = 0
			while (i <= block.size - needle.size) {
				if (needle.indices.all { block[i + it] == needle[it] }) {
					io.write(start + i, fresh.toByteArray(Charsets.US_ASCII))
					changed++
					i += needle.size
				} else i++
			}
		}
		return changed
	}

	/** Seconds from 1904 (QuickTime's epoch) to 1970. */
	private const val QT_EPOCH = 2_082_844_800L
	private const val APPLE_DATE = "com.apple.quicktime.creationdate"

	/** Writes [now] over a video's dates; returns how many it changed (0: not an MP4/MOV, or no dates in it). */
	fun patchVideo(io: Io, now: ZonedDateTime): Int {
		var changed = 0
		val qt = now.toEpochSecond() + QT_EPOCH

		fun times(at: Long) {
			val head = io.read(at, 1)
			if (head.isEmpty()) return
			if (head[0].toInt() == 1) {
				for (off in longArrayOf(4, 12)) if (u64(io.read(at + off, 8)) != 0L) { io.write(at + off, be(qt, 8)); changed++ }
			} else {
				for (off in longArrayOf(4, 8)) if (u32(io.read(at + off, 4)) != 0L) { io.write(at + off, be(qt, 4)); changed++ }
			}
		}

		/** iPhone's QuickTime metadata: `keys` names them, `ilst` holds the values by the key's 1-based index. */
		fun meta(start: Long, end: Long) {
			// MOV's meta is a plain box, MP4's has 4 bytes of version and flags first.
			val first = if (String(io.read(start + 4, 4), Charsets.US_ASCII) == "hdlr") start else start + 4
			val children = boxes(io, first, end)
			val keys = children.firstOrNull { it.type == "keys" } ?: return
			var index = 0
			var pos = keys.body + 8
			val count = u32(io.read(keys.body + 4, 4))
			for (i in 1..count) {
				if (pos + 8 > keys.end) break
				val size = u32(io.read(pos, 4))
				if (size < 8) break
				if (String(io.read(pos + 8, (size - 8).toInt()), Charsets.US_ASCII) == APPLE_DATE) { index = i.toInt(); break }
				pos += size
			}
			if (index == 0) return
			val ilst = children.firstOrNull { it.type == "ilst" } ?: return
			for (item in boxes(io, ilst.body, ilst.end)) {
				if (item.rawType != index.toLong()) continue
				val data = boxes(io, item.body, item.end).firstOrNull { it.type == "data" } ?: continue
				val at = data.body + 8
				val old = String(io.read(at, (data.end - at).toInt()), Charsets.US_ASCII)
				val fresh = isoLike(old, now) ?: continue
				io.write(at, fresh.toByteArray(Charsets.US_ASCII))
				changed++
			}
		}

		fun walk(start: Long, end: Long, depth: Int) {
			if (depth > 6) return
			for (b in boxes(io, start, end)) when (b.type) {
				"moov", "trak", "mdia" -> walk(b.body, b.end, depth + 1)
				"mvhd", "tkhd", "mdhd" -> times(b.body)
				"meta" -> if (depth == 1) meta(b.body, b.end)
			}
		}
		walk(0, io.size(), 0)
		return changed
	}

	/** [now] in the same shape as [old] ("2024-05-01T12:34:56-0300", "…-03:00" or "…Z"), or null for any other. */
	internal fun isoLike(old: String, now: ZonedDateTime): String? {
		val base = """\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}"""
		val pattern = when {
			old.matches(Regex("$base[+-]\\d{4}")) -> "yyyy-MM-dd'T'HH:mm:ssxx"
			old.matches(Regex("$base[+-]\\d{2}:\\d{2}")) -> "yyyy-MM-dd'T'HH:mm:ssxxx"
			old.matches(Regex("${base}Z")) -> return now.withZoneSameInstant(java.time.ZoneOffset.UTC).format(DateTimeFormatter.ofPattern("yyyy-MM-dd'T'HH:mm:ss'Z'"))
			else -> return null
		}
		return now.format(DateTimeFormatter.ofPattern(pattern))
	}

	private class Box(val rawType: Long, val body: Long, val end: Long) {
		val type get() = String(be(rawType, 4), Charsets.ISO_8859_1)
	}

	/** The boxes between [start] and [end], by their headers only (a 4K video's `mdat` is never read). */
	private fun boxes(io: Io, start: Long, end: Long): List<Box> {
		val out = ArrayList<Box>()
		var pos = start
		while (pos + 8 <= end) {
			val head = io.read(pos, 8)
			if (head.size < 8) break
			var size = u32(head.copyOfRange(0, 4))
			var header = 8L
			when (size) {
				1L -> { size = u64(io.read(pos + 8, 8)); header = 16 }
				0L -> size = end - pos
			}
			if (size < header || pos + size > end) break
			out += Box(u32(head.copyOfRange(4, 8)), pos + header, pos + size)
			pos += size
		}
		return out
	}

	private fun u32(b: ByteArray): Long = if (b.size < 4) 0 else b.take(4).fold(0L) { acc, x -> (acc shl 8) or (x.toLong() and 0xFF) }
	private fun u64(b: ByteArray): Long = if (b.size < 8) 0 else b.take(8).fold(0L) { acc, x -> (acc shl 8) or (x.toLong() and 0xFF) }
	private fun be(v: Long, n: Int) = ByteArray(n) { i -> (v shr (8 * (n - 1 - i))).toByte() }
}
