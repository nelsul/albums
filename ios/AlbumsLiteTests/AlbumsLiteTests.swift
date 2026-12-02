import AlbumsKit
import Foundation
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

@Suite struct UploadTests {
	@Test func exifTimesUseTheirOffset() {
		// 22:03:46 in Curitiba (-03:00) is 01:03:46 UTC the next day, whatever the phone's zone.
		let d = Uploader.exifDate("2026:11:14 22:03:46", offset: "-03:00")
		#expect(d == ISO8601DateFormatter().date(from: "2026-11-15T01:03:46Z"))
		#expect(Uploader.exifDate("2026:11:14 22:03:46", offset: "+05:30") == ISO8601DateFormatter().date(from: "2026-11-14T16:33:46Z"))
		#expect(Uploader.exifDate(nil, offset: "-03:00") == nil)
	}

	@Test func withoutAnOffsetTheTimeIsThePhones() {
		let d = Uploader.exifDate("2026:11:14 22:03:46", offset: nil)
		var cal = Calendar(identifier: .gregorian)
		cal.timeZone = .current
		#expect(cal.component(.hour, from: d!) == 22)
	}

	@Test func sizes() {
		#expect(mb(500) == "1 KB" && mb(3 << 20) == "3 MB" && mb(Int64(1.5 * Double(1 << 30))) == "1,5 GB")
	}
}

@Suite struct PushTests {
	/// A provisioning profile as iOS embeds it: binary signature bytes around the plist.
	private func provision(aps: String?) -> Data {
		let entitlements = aps.map { "<key>aps-environment</key><string>\($0)</string>" } ?? ""
		let plist = """
		<?xml version="1.0" encoding="UTF-8"?>
		<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
		<plist version="1.0"><dict><key>Name</key><string>Équipe</string><key>Entitlements</key><dict>\(entitlements)</dict></dict></plist>
		"""
		return Data([0x30, 0x82, 0x4E, 0xFF, 0x06, 0x09]) + Data(plist.utf8) + Data([0xA0, 0x82, 0x0B, 0x00])
	}

	@Test func developmentSigningIsSandbox() {
		#expect(Push.isSandbox(provision: provision(aps: "development")))
	}

	@Test func adHocAndStoreBuildsAreProduction() {
		#expect(!Push.isSandbox(provision: provision(aps: "production")))
		#expect(!Push.isSandbox(provision: provision(aps: nil)))
		// TestFlight and the App Store have no embedded profile at all.
		#expect(!Push.isSandbox(provision: nil))
		#expect(!Push.isSandbox(provision: Data("not a profile".utf8)))
	}
}
