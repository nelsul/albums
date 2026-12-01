import Foundation
import Testing
@testable import AlbumsKit

@Suite struct TripsTests {
	let start = Day("2026-11-11")!
	let end = Day("2026-11-18")!

	@Test func daysOfATrip() {
		let days = Trips.days(start, end)
		#expect(days.count == 8)
		#expect(days.first == start && days.last == end)
		#expect(Trips.days(end, start).isEmpty)
		#expect(Trips.days(nil, end).isEmpty)
	}

	@Test func dayNumberUsesThePhonesZone() {
		let sp = TimeZone(identifier: "America/Sao_Paulo")!
		// 01:30 UTC on the 12th is still the 11th in Brazil: day 1.
		#expect(Trips.dayNumber(start, end, moment: "2026-11-12T01:30:00Z", zone: sp) == 1)
		#expect(Trips.dayNumber(start, end, moment: "2026-11-12T01:30:00Z", zone: TimeZone(identifier: "UTC")!) == 2)
		#expect(Trips.dayNumber(start, end, moment: "2026-11-20T12:00:00Z", zone: sp) == nil)
		// Postgres sends microseconds and an offset.
		#expect(Trips.dayNumber(start, end, moment: "2026-11-14T15:43:51.123456-03:00", zone: sp) == 4)
	}

	@Test func ranges() {
		#expect(Trips.range(Day("2026-02-03"), Day("2026-02-10")) == "3–10 fev")
		#expect(Trips.range(Day("2026-01-28"), Day("2026-02-04")) == "28 jan – 4 fev")
		#expect(Trips.range(Day("2026-01-12"), nil) == "12 jan")
		#expect(Trips.range(nil, nil) == "")
	}

	@Test func today() {
		#expect(Trips.today(start, end, today: Day("2026-11-13")!) == 3)
		#expect(Trips.today(start, end, today: Day("2026-11-19")!) == nil)
	}
}

@Suite struct LabelTests {
	let sp = TimeZone(identifier: "America/Sao_Paulo")!

	@Test func moment() {
		#expect(Labels.moment("2026-02-05T14:42:00Z", zone: sp) == "Qui, 5 fev · 11:42")
	}

	@Test func ago() {
		let now = Moments.parse("2026-11-30T12:00:00Z")!
		#expect(Labels.ago("2026-11-30T11:59:30Z", now: now) == "agora")
		#expect(Labels.ago("2026-11-30T11:55:00Z", now: now) == "5 min")
		#expect(Labels.ago("2026-11-30T09:00:00Z", now: now) == "3 h")
		#expect(Labels.ago("2026-11-28T12:00:00Z", now: now) == "2 d")
		#expect(Labels.ago("2026-11-01T12:00:00Z", now: now, zone: sp) == "1 nov")
	}
}

@Suite struct ModelTests {
	@Test func mediaDecodesWithDefaultsAndPicksVersions() throws {
		let json = #"""
		{"id":"m1","album_id":"a1","kind":"photo","uploader":{"id":"u1","name":"Ana"},"created_at":"2026-11-14T19:00:00.123456+00:00",
		 "status":"ready","processing":"done","thumb_url":"https://t","display_url":"https://d","url":"https://o","unknown_field":1}
		"""#
		let m = try JSONDecoder().decode(Media.self, from: Data(json.utf8))
		#expect(m.gridURL == "https://t" && m.fullURL == "https://d" && m.quickURL == "" && m.aspect == nil)
		#expect(!m.isPending && m.likeCount == 0 && m.caption == "" && m.lat == nil)
		#expect(m.uploader.handle == "")
		#expect(m.moment == "2026-11-14T19:00:00.123456+00:00")
	}

	@Test func pendingMediaFallsBackToThePreview() throws {
		let json = #"{"id":"m1","album_id":"a1","kind":"video","uploader":{"id":"u1"},"status":"uploading","preview_url":"https://p"}"#
		let m = try JSONDecoder().decode(Media.self, from: Data(json.utf8))
		#expect(m.isPending && m.gridURL == "https://p" && m.fullURL == "https://p" && m.playURL == "")
	}

	@Test func neverTheOriginal() throws {
		// Ready but not optimized (processing failed): the thumbnail, not the HEIC or MOV original.
		let photo = try JSONDecoder().decode(Media.self, from: Data(#"{"id":"m","album_id":"a","kind":"photo","uploader":{"id":"u"},"status":"ready","processing":"failed","thumb_url":"https://t","url":"https://o"}"#.utf8))
		#expect(photo.fullURL == "https://t" && photo.canSave)
		let video = try JSONDecoder().decode(Media.self, from: Data(#"{"id":"v","album_id":"a","kind":"video","uploader":{"id":"u"},"status":"ready","processing":"pending","url":"https://o"}"#.utf8))
		#expect(video.playURL == "")
	}

	@Test func albumKinds() throws {
		let a = try JSONDecoder().decode(Album.self, from: Data(#"{"id":"a","kind":"night_out","title":"Sexta","role":"owner"}"#.utf8))
		#expect(a.albumKind == .nightOut && a.isOwner && a.memberCount == 1)
		#expect(AlbumKind.of("party") == .other)
	}
}

@Suite struct FeedTests {
	func m(_ id: String, _ at: String, likes: Int = 0) -> Media {
		try! JSONDecoder().decode(Media.self, from: Data(#"{"id":"\#(id)","album_id":"a","kind":"photo","uploader":{"id":"u"},"taken_at":"\#(at)","like_count":\#(likes)}"#.utf8))
	}

	@Test func aFreshFirstPageReplacesTheTopAndKeepsTheRest() {
		let old = [m("e", "2026-11-18T10:00:00Z"), m("d", "2026-11-17T10:00:00Z"), m("c", "2026-11-16T10:00:00Z"), m("b", "2026-11-12T10:00:00Z"), m("a", "2026-11-11T10:00:00Z")]
		// Since: "f" arrived, "e" was deleted, "d" got a like. The page reaches down to "c".
		let page = [m("f", "2026-11-19T09:00:00-03:00"), m("d", "2026-11-17T10:00:00Z", likes: 1), m("c", "2026-11-16T10:00:00Z")]
		let merged = Feeds.mergeTop(old, page)
		#expect(merged.map(\.id) == ["f", "d", "c", "b", "a"])
		#expect(merged[1].likeCount == 1)
	}

	@Test func anUploadWithAnOldDateLandsInItsPlace() {
		let merged = Feeds.mergeTop([m("c", "2026-11-16T10:00:00Z"), m("a", "2026-11-11T10:00:00Z")], [m("c", "2026-11-16T10:00:00Z"), m("b", "2026-11-12T10:00:00Z")])
		#expect(merged.map(\.id) == ["c", "b", "a"])
	}

	@Test func anEmptyPageChangesNothing() {
		#expect(Feeds.mergeTop([m("a", "2026-11-11T10:00:00Z")], []).map(\.id) == ["a"])
	}
}

@Suite struct PeopleTests {
	@Test func handles() {
		#expect(Handles.clean(" @Ana.Lima! ") == "ana.lima")
		#expect(Handles.isValid("ana_l") && !Handles.isValid("an") && !Handles.isValid("Ana"))
		#expect(Handles.suggestion(name: "Ana Lúcia Souza", email: "x@example.test") == "analuciasouza")
		#expect(Handles.suggestion(name: "", email: "bruno.dev@example.test") == "bruno.dev")
		#expect(Handles.suggestion(name: "Jo", email: "jo@example.test") == "")
	}

	@Test func aNewAccountNeedsAProfile() throws {
		let new = try JSONDecoder().decode(AccountMe.self, from: Data(#"{"id":"1","email":"new@example.test","name":"","handle":null,"avatar_url":""}"#.utf8))
		#expect(new.needsProfile)
		let done = try JSONDecoder().decode(AccountMe.self, from: Data(#"{"id":"1","email":"a@example.test","name":"Ana","handle":"ana"}"#.utf8))
		#expect(!done.needsProfile)
	}
}

@Suite struct NotificationModelTests {
	@Test func decodesAPageAndACover() throws {
		let page = try JSONDecoder().decode(NotificationPage.self, from: Data(#"""
		{"items":[{"id":"n1","kind":"media","text":"Bruno enviou 3 fotos e vídeos em Praia.","actor":{"id":"u1","name":"Bruno"},
		 "album_id":"a1","album_title":"Praia","media_id":"m1","count":3,"created_at":"2026-11-30T18:31:14.508212-04:00","read":false}],"next":null,"unread":1}
		"""#.utf8))
		#expect(page.unread == 1 && page.items[0].count == 3 && page.items[0].thumbURL == "" && page.items[0].mediaID == "m1")
		let a = try JSONDecoder().decode(Album.self, from: Data(#"{"id":"a","kind":"trip","title":"T","cover_url":"https://c","cover_media_id":null}"#.utf8))
		#expect(a.coverURL == "https://c" && a.coverMediaID == nil)
	}
}

@Suite struct InviteModelTests {
	@Test func decodesAWaitingPreview() throws {
		let p = try JSONDecoder().decode(InvitePreview.self, from: Data(#"""
		{"album_id":"a1","kind":"trip","title":"Floripa","owner":{"id":"u1","name":"Ana"},"cover_url":"https://c","state":"invited",
		 "invited_by":{"id":"u1","name":"Ana"},"since":"2026-11-30T18:31:14Z","member_count":2}
		"""#.utf8))
		#expect(p.isInvited && !p.isRequested && !p.isMember && p.coverURL == "https://c" && p.invitedBy?.name == "Ana")
	}

	@Test func anOlderServerStillSaysWhoIsIn() throws {
		let p = try JSONDecoder().decode(InvitePreview.self, from: Data(#"{"album_id":"a1","kind":"trip","title":"T","owner":{"id":"u1"},"is_member":true}"#.utf8))
		#expect(p.state == "member" && p.coverURL == "")
	}

	@Test func ownerSideLists() throws {
		let w = try JSONDecoder().decode(AlbumWaiting.self, from: Data(#"{"invited":[],"requests":[{"id":"u2","name":"Carla","handle":"carla","since":"2026-11-30T18:31:14Z"}]}"#.utf8))
		#expect(w.requests.first?.handle == "carla" && w.invited.isEmpty)
	}
}

@Suite struct StableHashTests {
	// The same numbers as StableHashTest on Android: a person's avatar has the same color on both.
	@Test func sameAsAndroid() {
		#expect(stableHash("ana") == 409224)
		#expect(stableHash("bruno") == 2353)
		#expect(stableHash("davi") == 371882)
		#expect(stableHash("joão") == 368519)
		#expect(stableHash("") == 5381)
	}
}

@Suite struct RoteiroTests {
	let json = #"""
	{"places":[{"id":"p1","name":"Joaquina","category":"passeio","address":"","lat":-27.6,"lng":-48.4,"hours":"","note":"","link":"","photos":["m1"]}],
	 "stops":[{"id":"s1","day":"2026-11-16","time":"9h","place_id":"p1","label":"","transport":"carro","note":"","visited_at":null}],
	 "stays":[{"id":"a","kind":"airbnb","name":"Lagoa","address":"","lat":0,"lng":0,"link":"","check_in":"2026-11-11","check_out":"2026-11-14","guests":["u1"]},
	          {"id":"h","kind":"hotel","name":"Centro","address":"","lat":0,"lng":0,"link":"","check_in":"2026-11-14","check_out":null,"guests":[]}]}
	"""#

	@Test func decodesAndFindsTheDaysStays() throws {
		let r = try JSONDecoder().decode(Roteiro.self, from: Data(json.utf8))
		#expect(r.place(r.stops[0].placeID)?.name == "Joaquina" && r.stops(on: Day("2026-11-16")!).count == 1)
		// The 12th: Lagoa all day. The 14th (moving day): wakes at Lagoa, sleeps at the hotel.
		let d12 = r.stays(of: "u1", on: Day("2026-11-12")!)
		#expect(d12.morning?.id == "a" && d12.night?.id == "a")
		let d14 = r.stays(of: "u1", on: Day("2026-11-14")!)
		#expect(d14.morning?.id == "a" && d14.night?.id == "h")
		// Someone not in Lagoa's guests only has the hotel (no guests = everyone).
		#expect(r.stays(of: "u2", on: Day("2026-11-12")!).night?.id == nil)
		#expect(r.stays(of: "u2", on: Day("2026-11-15")!).night?.id == "h")
	}

	@Test func encodesStopsInTheAPIsShape() throws {
		let data = try JSONEncoder().encode(StopInput(time: "9h", placeID: "p1"))
		let obj = try JSONSerialization.jsonObject(with: data) as! [String: Any]
		#expect(obj["place_id"] as? String == "p1" && obj["time"] as? String == "9h")
	}
}
