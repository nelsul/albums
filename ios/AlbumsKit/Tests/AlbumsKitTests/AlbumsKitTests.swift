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
		// A newer build is told to an older app; the same one, a newer app, or one with nowhere to get it, isn't.
		let release = AppRelease(version: "0.2.4", build: 9, url: "https://example.test/testflight")
		#expect(release.newer(than: 8) == release)
		#expect(release.newer(than: 9) == nil)
		#expect(release.newer(than: 10) == nil)
		#expect(AppRelease(version: "0.2.4", build: 9, url: "").newer(than: 1) == nil)
		// On an album's tag another year says so.
		#expect(Trips.dated(Day("2026-02-03"), Day("2026-02-10"), today: Day("2026-12-19")!) == "3–10 fev")
		#expect(Trips.dated(Day("2023-10-21"), nil, today: Day("2026-12-19")!) == "21 out 2023")
		#expect(Trips.dated(Day("2025-12-28"), Day("2026-01-04"), today: Day("2026-12-19")!) == "28 dez – 4 jan")
		#expect(Trips.dated(Day("2025-11-11"), Day("2025-11-16"), today: Day("2026-12-19")!) == "11–16 nov 2025")
	}

	@Test func today() {
		#expect(Trips.today(start, end, today: Day("2026-11-13")!) == 3)
		#expect(Trips.today(start, end, today: Day("2026-11-19")!) == nil)
	}
}

@Suite struct LabelTests {
	let sp = TimeZone(identifier: "America/Sao_Paulo")!

	@Test func moment() {
		let now = Moments.parse("2026-12-19T12:00:00Z")!
		#expect(Labels.moment("2026-02-05T14:42:00Z", now: now, zone: sp) == "Qui, 5 fev · 11:42")
		// Another year says so; a date whose hour isn't known shows its day alone.
		#expect(Labels.moment("2023-10-21T23:10:00Z", now: now, zone: sp) == "Sáb, 21 out 2023 · 20:10")
		#expect(Labels.moment("2023-10-21T15:00:00Z", dayOnly: true, now: now, zone: sp) == "Sáb, 21 out 2023")
		// New Year's Eve in Brazil is still last year there.
		#expect(Labels.moment("2027-01-01T01:30:00Z", now: Moments.parse("2027-01-02T12:00:00Z")!, zone: sp) == "Qui, 31 dez 2026 · 22:30")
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

	@Test func christmas() throws {
		// Games Night's Amigo oculto albums come as this kind.
		let a = try JSONDecoder().decode(Album.self, from: Data(#"{"id":"a","kind":"christmas","title":"Amigo oculto","role":"member"}"#.utf8))
		#expect(a.albumKind == .christmas && a.albumKind.label == "Natal" && !a.isOwner)
		#expect(AlbumKind.of("christmas") == .christmas)
		#expect(NewAlbum(kind: .christmas, title: "Natal da família").kind == "christmas")
		// Before Other, the catch-all, which stays last in every list of kinds.
		#expect(Array(AlbumKind.allCases.suffix(2)) == [.christmas, .other])
	}

	@Test func editsSayWhichKindsTheAppKnows() {
		// The X-Albums-Kinds header: with it, the API lets an edit turn a Christmas album into Other.
		#expect(AlbumKind.known == "trip,wedding,birthday,day_out,night_out,christmas,other")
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

	@Test func placesChangeDays() throws {
		let r = try JSONDecoder().decode(Roteiro.self, from: Data(#"""
		{"places":[], "stays":[], "stops":[
		 {"id":"a","day":"2026-11-17","time":"9h","place_id":"p2","label":"","transport":"","note":"","visited_at":null},
		 {"id":"b","day":"2026-11-17","time":"","place_id":null,"label":"Casa","transport":"","note":"","visited_at":null},
		 {"id":"c","day":"2026-11-16","time":"8h","place_id":"p1","label":"","transport":"","note":"","visited_at":"2026-11-16T12:00:00Z"},
		 {"id":"d","day":"2026-11-16","time":"","place_id":"p2","label":"","transport":"uber","note":"","visited_at":null},
		 {"id":"e","day":"2026-11-15","time":"","place_id":"p2","label":"","transport":"","note":"","visited_at":null}]}
		"""#.utf8))
		let d16 = Day("2026-11-16")!, d17 = Day("2026-11-17")!
		#expect(r.days(of: "p2").map(\.iso) == ["2026-11-15", "2026-11-16", "2026-11-17"])
		#expect(r.days(of: "p3").isEmpty)
		#expect(r.adding(place: "p3", to: d16).map { $0.placeID } == ["p1", "p2", "p3"])
		#expect(r.adding(place: "p3", to: d16).map(\.id) == ["c", "d", nil])
		#expect(r.removing(place: "p2", from: d16).map(\.id) == ["c"])
		// 8h goes before 9h on the 17th, with its id (the API moves it and keeps "Fomos!").
		#expect(r.moving(r.stops[2], to: d17).map(\.id) == ["c", "a", "b"])
		// Without a time, at the end; moving onto its own day changes nothing.
		#expect(r.moving(r.stops[3], to: d17).map(\.id) == ["a", "b", "d"])
		#expect(r.moving(r.stops[3], to: d16).map(\.id) == ["c", "d"])
	}

	@Test func encodesStopsInTheAPIsShape() throws {
		let data = try JSONEncoder().encode(StopInput(time: "9h", placeID: "p1"))
		let obj = try JSONSerialization.jsonObject(with: data) as! [String: Any]
		#expect(obj["place_id"] as? String == "p1" && obj["time"] as? String == "9h")
	}
}

@Suite struct FastFeedTests {
	func m(_ id: String, _ at: String) -> Media {
		try! JSONDecoder().decode(Media.self, from: Data(#"{"id":"\#(id)","album_id":"a","kind":"photo","uploader":{"id":"u"},"taken_at":"\#(at)"}"#.utf8))
	}

	@Test func parsesEveryShapeTheAPISends() {
		let utc = Moments.parse("2026-11-14T18:00:00Z")!
		#expect(Moments.parse("2026-11-14T15:00:00-03:00") == utc)
		#expect(Moments.parse("2026-11-14T15:00:00.000-03:00") == utc)
		#expect(abs(Moments.parse("2026-11-14T15:00:00.123456-03:00")!.timeIntervalSince(utc) - 0.123) < 0.001)
		#expect(abs(Moments.parse("2026-11-14T18:00:00.5Z")!.timeIntervalSince(utc) - 0.5) < 0.001)
		#expect(Moments.parse("") == nil)
		#expect(Moments.parse("nope") == nil)
	}

	@Test func sortsLikeTheComparator() {
		let items = [m("a", "2026-11-11T10:00:00Z"), m("c", "2026-11-16T10:00:00Z"), m("b", "2026-11-16T10:00:00Z"), m("d", "2026-11-12T10:00:00.250Z")]
		#expect(Feeds.sorted(items).map(\.id) == items.sorted(by: Feeds.before).map(\.id))
		#expect(Feeds.sorted(items).map(\.id) == ["c", "b", "d", "a"])
	}

	@Test func insertsInItsPlace() {
		let feed = [m("c", "2026-11-16T10:00:00Z"), m("a", "2026-11-11T10:00:00Z")]
		#expect(Feeds.inserting(m("b", "2026-11-12T10:00:00Z"), into: feed).map(\.id) == ["c", "b", "a"])
		#expect(Feeds.inserting(m("z", "2026-12-01T10:00:00Z"), into: feed).map(\.id) == ["z", "c", "a"])
		#expect(Feeds.inserting(m("c", "2026-11-10T10:00:00Z"), into: feed).map(\.id) == ["a", "c"])
	}

	@Test func daysAreStretchesOfTheFeed() {
		let sp = TimeZone(identifier: "America/Sao_Paulo")!
		let feed = Feeds.sorted([
			m("x", "2026-11-20T12:00:00Z"), // after the trip
			m("c", "2026-11-13T12:00:00Z"), m("b2", "2026-11-12T13:00:00Z"), m("b1", "2026-11-12T12:00:00Z"),
			m("a", "2026-11-12T01:30:00Z"), // still the 11th in Brazil
		])
		let r = Feeds.dayRanges(feed, start: Day("2026-11-11"), end: Day("2026-11-18"), zone: sp)
		#expect(r[3].map { Array(feed[$0]).map(\.id) } == ["c"])
		#expect(r[2].map { Array(feed[$0]).map(\.id) } == ["b2", "b1"])
		#expect(r[1].map { Array(feed[$0]).map(\.id) } == ["a"])
		#expect(r[10] == nil)
		#expect(Feeds.dayRanges(feed, start: nil, end: nil).isEmpty)
	}

	@Test func dayNamesForVoiceOver() {
		let d = Day("2026-12-01")!
		#expect(d.weekdayName == "terça-feira")
		#expect(d.spoken == "1 de dezembro")
		#expect(d.weekdayShort == "TER")
	}

	@Test func aCancelledRequestIsNotALostConnection() {
		#expect(HTTP.cancelled(CancellationError()))
		#expect(HTTP.cancelled(URLError(.cancelled)))
		#expect(!HTTP.cancelled(URLError(.notConnectedToInternet)))
		#expect(!HTTP.cancelled(APIError(status: 0, message: "x")))
	}

	/// An upload waits out a lost connection or a stumbling server, and gives up when the server says no.
	@Test func whatIsWorthTryingAgainByItself() {
		#expect(APIError(status: 0, message: "x", offline: true).isTemporary)
		#expect(APIError(status: 502, message: "x").isTemporary)
		#expect(APIError(status: 429, message: "x").isTemporary)
		#expect(!APIError(status: 404, message: "x").isTemporary)
		#expect(!APIError(status: 401, message: "x").isTemporary)
		// An answer the app couldn't read isn't a lost connection.
		#expect(!APIError(status: 0, message: "x").isTemporary)
	}
}

@Suite struct RoteiroTextTests {
	@Test func hoursInPortuguese() {
		#expect(Hours.portuguese("8 AM–8 PM") == "8h–20h")
		#expect(Hours.portuguese("11:30 AM–3 PM, 7–11 PM") == "11h30–15h, 7–23h")
		#expect(Hours.portuguese("12 AM–12 PM") == "0h–12h")
		#expect(Hours.portuguese("Closed") == "Fechado")
		#expect(Hours.portuguese("Mo-Fr 08:00-18:00") == "Mo-Fr 08:00-18:00")
	}

	@Test func transportsAndTimes() {
		#expect(Stops.transportLabel("uber") == "Uber")
		#expect(Stops.transportLabel("a pé") == "A pé")
		#expect(Stops.transportLabel("barco") == "Barco")
		#expect(Stops.minutes("9h") == 540)
		#expect(Stops.minutes("14h30") == 870)
		#expect(Stops.minutes("9:05") == 545)
		#expect(Stops.minutes("") == nil)
		#expect(Stops.minutes("tarde") == nil)
		#expect(Stops.label(minutes: 870) == "14h30")
		#expect(Stops.label(minutes: 545) == "9h05")
	}
}

@Suite struct SaveQuestionTests {
	@Test func theWordsAgreeWithWhatsSaved() {
		let photo = SaveQuestion(count: 1, videos: 0, bytes: 1_000_000)
		#expect(photo.title == "Salvar a foto na galeria")
		#expect(photo.asNew == "Como nova")
		#expect(photo.originalHint == "No dia em que foi tirada")
		#expect(photo.note == nil)
		#expect(photo.message == "Como nova: no topo da galeria, como se fosse de agora.\nCom a data original: no dia em que foi tirada.")
		#expect(SaveQuestion(count: 1, videos: 1, bytes: 0).asNew == "Como novo")
		#expect(SaveQuestion(count: 2, videos: 0, bytes: 0).asNew == "Como novas")
		let mixed = SaveQuestion(count: 2, videos: 1, bytes: 0)
		#expect(mixed.title == "Salvar 2 itens na galeria")
		#expect(mixed.asNew == "Como novos")
		#expect(mixed.originalHint == "Cada um no dia em que foi feito")
		#expect(SaveQuestion(count: 60, videos: 0, bytes: 1_500_000_000).note == "São os originais, cerca de 1,5 GB. Use o Wi-Fi.")
		#expect(SaveQuestion.size(2_600_000) == "3 MB")
	}
}
