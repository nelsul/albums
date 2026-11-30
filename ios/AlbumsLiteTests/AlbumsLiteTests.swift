import Testing
@testable import AlbumsLite

@Suite struct ComponentTests {
	@Test func mediaKeyDropsTheSignature() {
		#expect(mediaKey("https://r2.example/derived/a/b/thumb.webp?X-Amz-Signature=abc") == "https://r2.example/derived/a/b/thumb.webp")
		#expect(mediaKey("https://r2.example/x.webp") == "https://r2.example/x.webp")
	}

	@Test func avatarColorsAreStable() {
		#expect(stableHash("ana") == stableHash("ana"))
		#expect(stableHash("ana") != stableHash("bruno"))
	}

	@Test func carouselIndexWraps() {
		#expect(mod(-1, 4) == 3 && mod(5, 4) == 1)
	}
}
