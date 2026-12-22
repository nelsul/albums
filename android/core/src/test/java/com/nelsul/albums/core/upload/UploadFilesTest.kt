package com.nelsul.albums.core.upload

import com.nelsul.albums.core.Http
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test
import java.time.Instant

class UploadFilesTest {
	@Test fun aVideosDateIsRead() = assertEquals(Instant.parse("2026-11-15T23:50:17Z"), videoMoment("20261115T235017.000Z"))

	@Test fun aVideoWithoutADateHasNone() {
		// What Android answers for a file that never had one: 1904, or 1970.
		assertNull(videoMoment("19040101T000000.000Z"))
		assertNull(videoMoment("19031231T000000.000Z"))
		assertNull(videoMoment("19700101T000000.000Z"))
		assertNull(videoMoment(null))
		assertNull(videoMoment("junk"))
	}

	@Test fun findsTheCopyAnUploadReadsFrom() {
		val a = "com.nelsul.albums.files"
		assertEquals("5f0c", Inbox.entryOf(a, "content://$a/inbox/5f0c/IMG%201.jpg"))
		// Copies of older versions sat right in the inbox.
		assertEquals("5f0c.mp4", Inbox.entryOf(a, "content://$a/inbox/5f0c.mp4"))
		assertNull(Inbox.entryOf(a, "content://media/external/images/media/12"))
		assertNull(Inbox.entryOf(a, "content://$a/inbox/"))
	}

	@Test fun sharedFilesKeepTheirName() {
		assertEquals("Praia do Rosa.mp4", Inbox.safeName("Praia do Rosa.mp4", "mp4"))
		assertEquals("passwd.jpg", Inbox.safeName("../../etc/passwd", "jpg"))
		assertEquals("arquivo.jpg", Inbox.safeName(null, "jpg"))
		assertEquals("arquivo.jpg", Inbox.safeName("..", "jpg"))
		assertEquals("a".repeat(80) + ".png", Inbox.safeName("a".repeat(300) + ".png", "jpg"))
	}

	/** The queue saved by a version that didn't write whose upload it is still opens, and belongs to nobody yet. */
	@Test fun readsAnOldQueue() {
		val old = Http.json.decodeFromString<List<UploadJob>>("""[{"id":"1","albumId":"a","sourceUri":"content://x","assetId":"9"}]""").single()
		assertEquals("", old.session)
		assertEquals("", old.owner)
	}
}
