package com.nelsul.albums.core

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.File
import java.nio.file.Files

class KeptPhotosTest {
	private val root: File = Files.createTempDirectory("kept").toFile().also { KeptPhotos.use(it) }
	private val album = "2b36238b-03af-4ce2-8813-703572841084"
	private val photo = "3b84d103-df5c-4916-a731-81cf2d2c7e96"

	@Test fun aThumbnailAndAFullScreenPhotoHaveAPlace() {
		val thumb = KeptPhotos.spot("https://r2.example/albums/derived/$album/$photo/thumb.webp?X-Amz-Signature=abc")
		assertEquals(album, thumb?.album)
		assertEquals(File(File(root, album), "$photo-thumb.webp"), thumb?.file)
		assertNotNull(KeptPhotos.spot("https://r2.example/derived/$album/$photo/display.webp"))
	}

	@Test fun postersVideosPreviewsAndOtherAddressesAreNotKept() {
		assertNull(KeptPhotos.spot("https://r2.example/derived/$album/$photo/poster.webp"))
		assertNull(KeptPhotos.spot("https://r2.example/derived/$album/$photo/video.mp4"))
		assertNull(KeptPhotos.spot("https://r2.example/previews/$album/$photo.jpg"))
		assertNull(KeptPhotos.spot("https://accounts.example/avatars/ana.jpg"))
		assertNull(KeptPhotos.spot("https://r2.example/derived/$album/thumb.webp"))
	}

	@Test fun anAddressCannotPointOutsideTheFolder() {
		assertNull(KeptPhotos.spot("https://r2.example/derived/../$photo/thumb.webp"))
		assertNull(KeptPhotos.spot("https://r2.example/derived/$album/../thumb.webp"))
		assertNull(KeptPhotos.spot("https://r2.example/derived/a%2Fb/$photo/thumb.webp"))
	}

	@Test fun aPictureMovesInOnceAndIsFoundAfter() {
		val spot = KeptPhotos.spot("https://r2.example/derived/$album/$photo/thumb.webp")!!
		assertNull(KeptPhotos.kept(spot))
		var copies = 0
		repeat(2) { KeptPhotos.adopt(spot) { to -> copies++; to.writeText("picture"); true } }
		// The copy runs behind: wait for it.
		val deadline = System.currentTimeMillis() + 5_000
		while (!spot.file.exists() && System.currentTimeMillis() < deadline) Thread.sleep(20)
		assertTrue(spot.file.exists())
		assertEquals(1, copies)
		assertEquals(spot.file, KeptPhotos.kept(KeptPhotos.spot("https://r2.example/derived/$album/$photo/thumb.webp?sig=other")!!))
	}
}
