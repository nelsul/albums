package com.nelsul.albums.core

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class UpdateTest {
	private val release = AppRelease("0.2.4", 8, "https://example.test/albums.apk")

	@Test fun anOlderBuildIsToldOfTheNewOne() = assertEquals(release, Repo.newer(release, 7))

	@Test fun theSameBuildOrANewerOneIsToldNothing() {
		assertNull(Repo.newer(release, 8))
		assertNull(Repo.newer(release, 9))
	}

	@Test fun aReleaseWithNowhereToGetItIsntTold() {
		assertNull(Repo.newer(release.copy(url = ""), 1))
		assertNull(Repo.newer(release.copy(url = "http://example.test/albums.apk"), 1))
	}
}
