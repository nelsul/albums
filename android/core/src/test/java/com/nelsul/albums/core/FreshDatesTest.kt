package com.nelsul.albums.core

import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.ByteArrayOutputStream
import java.io.File
import java.io.RandomAccessFile
import java.time.ZonedDateTime

class FreshDatesTest {
	private val now = ZonedDateTime.parse("2026-12-01T18:30:05-03:00")
	private val nowQt = now.toEpochSecond() + 2_082_844_800L
	private val oldQt = ZonedDateTime.parse("2024-05-01T12:34:56-03:00").toEpochSecond() + 2_082_844_800L

	private fun box(type: String, vararg parts: ByteArray): ByteArray {
		val body = parts.fold(ByteArray(0)) { a, b -> a + b }
		return be(8L + body.size, 4) + type.toByteArray(Charsets.ISO_8859_1) + body
	}
	private fun be(v: Long, n: Int) = ByteArray(n) { i -> (v shr (8 * (n - 1 - i))).toByte() }

	/** An iPhone-like MOV: ftyp, mdat, then moov with QuickTime metadata. */
	private fun mov(): ByteArray {
		val mvhd = box("mvhd", byteArrayOf(0, 0, 0, 0), be(oldQt, 4), be(oldQt, 4), be(600, 4), ByteArray(80))
		val tkhd = box("tkhd", byteArrayOf(1, 0, 0, 0), be(oldQt, 8), be(oldQt, 8), ByteArray(70))
		val mdhd = box("mdhd", byteArrayOf(0, 0, 0, 0), be(oldQt, 4), be(0, 4), ByteArray(12))
		val key = { name: String -> be(8L + name.length, 4) + "mdta".toByteArray() + name.toByteArray() }
		val keys = box("keys", ByteArray(4), be(2, 4), key("com.apple.quicktime.make"), key("com.apple.quicktime.creationdate"))
		val data = { text: String -> box("data", be(1, 4), ByteArray(4), text.toByteArray()) }
		val ilst = box("ilst", be(8L + 8 + 8 + 5, 4) + be(1, 4) + data("Apple"), be(8L + 8 + 8 + 24, 4) + be(2, 4) + data("2024-05-01T12:34:56-0300"))
		val meta = box("meta", box("hdlr", ByteArray(25)), keys, ilst)
		val moov = box("moov", mvhd, box("trak", tkhd, box("mdia", mdhd)), meta)
		return box("ftyp", "qt  ".toByteArray(), ByteArray(4)) + box("mdat", ByteArray(64) { 7 }) + moov
	}

	private fun patched(bytes: ByteArray): Pair<Int, ByteArray> {
		val f = File.createTempFile("fresh", ".mov").apply { writeBytes(bytes); deleteOnExit() }
		RandomAccessFile(f, "rw").use { raf ->
			val n = FreshDates.patchVideo(FreshDates.Io(raf.channel, raf.channel), now)
			return n to f.readBytes()
		}
	}

	private fun ByteArray.indexOf(x: ByteArray, from: Int = 0) = (from..size - x.size).firstOrNull { i -> x.indices.all { this[i + it] == x[it] } } ?: -1

	@Test fun everyDateInAVideoBecomesNow() {
		val before = mov()
		val (n, after) = patched(before)
		// mvhd (creation, modification), tkhd v1 (both), mdhd (creation; modification was 0), the Apple date.
		assertEquals(6, n)
		assertEquals(before.size, after.size)
		assertEquals(-1, after.indexOf(be(oldQt, 4)))
		assertEquals(-1, after.indexOf(be(oldQt, 8)))
		assertTrue(after.indexOf(be(nowQt, 8)) > 0)
		assertTrue(after.indexOf("2026-12-01T18:30:05-0300".toByteArray()) > 0)
		// Nothing else moved: the picture's bytes and the other keys are as they were.
		assertArrayEquals(before.copyOfRange(0, 88), after.copyOfRange(0, 88))
		assertTrue(after.indexOf("Apple".toByteArray()) > 0)
	}

	@Test fun notAVideoIsLeftAlone() {
		val jpeg = byteArrayOf(0xFF.toByte(), 0xD8.toByte(), 0xFF.toByte(), 0xE1.toByte()) + ByteArray(100)
		val (n, after) = patched(jpeg)
		assertEquals(0, n)
		assertArrayEquals(jpeg, after)
	}

	@Test fun aTruncatedVideoDoesntCrash() {
		val cut = mov().let { it.copyOf(it.size - 40) }
		patched(cut)
	}

	@Test fun exifStringsAreSwappedOnlyAsWholeValues() {
		val block = "MM\u0000*2024:05:01 12:34:56\u0000xx2024:05:01 12:34:56\u0000-03:00\u0000 2024:05:01 12:34:56.123 -03:00x".toByteArray(Charsets.US_ASCII)
		val f = File.createTempFile("exif", ".heic").apply { writeBytes(ByteArray(10) + block); deleteOnExit() }
		RandomAccessFile(f, "rw").use { raf ->
			val n = FreshDates.patchStrings(FreshDates.Io(raf.channel, raf.channel), 10, block.size,
				mapOf("2024:05:01 12:34:56" to "2026:12:01 18:30:05", "-03:00" to "+01:00"))
			assertEquals(3, n)
		}
		val after = String(f.readBytes().copyOfRange(10, 10 + block.size), Charsets.US_ASCII)
		assertEquals("MM\u0000*2026:12:01 18:30:05\u0000xx2026:12:01 18:30:05\u0000+01:00\u0000 2024:05:01 12:34:56.123 -03:00x", after)
	}

	@Test fun appleDatesKeepTheirShape() {
		assertEquals("2026-12-01T18:30:05-0300", FreshDates.isoLike("2024-05-01T12:34:56+0100", now))
		assertEquals("2026-12-01T18:30:05-03:00", FreshDates.isoLike("2024-05-01T12:34:56+01:00", now))
		assertEquals("2026-12-01T21:30:05Z", FreshDates.isoLike("2024-05-01T12:34:56Z", now))
		assertNull(FreshDates.isoLike("May 1st", now))
	}

	@Test fun exifShapes() {
		assertEquals("2026:12:01 18:30:05", FreshDates.exifDate(now))
		assertEquals("-03:00", FreshDates.exifOffset(now))
		assertTrue(FreshDates.isExifDate("2024:05:01 12:34:56".toByteArray()))
		assertTrue(FreshDates.isExifOffset("+01:00".toByteArray()))
		assertTrue(!FreshDates.isExifDate("    :  :     :  :  ".toByteArray()))
	}

	private fun m(kind: String, size: Long = 1_000_000) = Media(id = "x", albumId = "a", kind = kind, uploader = Person("u"), url = "https://x", sizeBytes = size)

	@Test fun theQuestionAgreesWithWhatsSaved() {
		Saver.ask(listOf(m("photo"))).run { assertEquals("Salvar a foto na galeria", title); assertEquals("Como nova", asNew); assertEquals("No dia em que foi tirada", originalHint); assertNull(note) }
		Saver.ask(listOf(m("video"))).run { assertEquals("Como novo", asNew); assertEquals("No dia em que foi gravado", originalHint) }
		Saver.ask(listOf(m("photo"), m("photo"))).run { assertEquals("Salvar 2 fotos na galeria", title); assertEquals("Como novas", asNew) }
		Saver.ask(listOf(m("photo"), m("video"))).run { assertEquals("Salvar 2 itens na galeria", title); assertEquals("Como novos", asNew); assertEquals("Cada um no dia em que foi feito", originalHint) }
		Saver.ask(List(60) { m("photo", 25_000_000) }).run { assertEquals("São os originais, cerca de 1,5 GB. Use o Wi-Fi.", note) }
		assertEquals("3 MB", Saver.size(2_600_000))
	}
}
