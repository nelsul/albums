import AlbumsKit
import SwiftUI

/// The albums, Apple Invites style: the album happening now (or the newest) big, with a glass bar over
/// its cover, then the others two by two. The page's backdrop takes the featured cover's colors.
struct HomeView: View {
	@EnvironmentObject private var repo: Repo
	@State private var filter: AlbumKind?
	@State private var error: String?
	@State private var creating = false
	@State private var joining = false

	private var shown: [Album] { (repo.albums ?? []).filter { filter == nil || $0.albumKind == filter } }
	private var featured: Album? { shown.first(where: repo.happeningNow) ?? shown.first }
	private var others: [Album] { shown.filter { $0.id != featured?.id } }

	var body: some View {
		ScrollView {
			VStack(alignment: .leading, spacing: 0) {
				header
				chips.padding(.top, 14)
				if let error { Text(error).font(Type.label).foregroundStyle(Ink.error).padding(.horizontal, 20).padding(.top, 12) }
				if !repo.waiting.isEmpty {
					Text("Convites e pedidos").font(Type.heading).foregroundStyle(Ink.text).padding(.horizontal, 20).padding(.top, 22).padding(.bottom, 10)
					VStack(spacing: 12) { ForEach(repo.waiting, id: \.albumID) { WaitingCard(preview: $0) } }.padding(.horizontal, 20)
				}
				if let a = featured {
					NavigationLink(value: Route.album(a.id)) { FeaturedCard(album: a, cover: repo.coverOf(a)) }
						.buttonStyle(.plain)
						.padding(.horizontal, 20).padding(.top, 18)
				} else if repo.albums != nil {
					Text("Nenhum álbum ainda.").font(Type.body).foregroundStyle(Ink.muted).padding(20)
				}
				if !others.isEmpty {
					Text("Outros álbuns").font(Type.heading).foregroundStyle(Ink.text).padding(.horizontal, 20).padding(.top, 26).padding(.bottom, 12)
					LazyVGrid(columns: [GridItem(.adaptive(minimum: 160, maximum: 260), spacing: 12)], spacing: 12) {
						ForEach(others) { a in
							NavigationLink(value: Route.album(a.id)) { SmallCard(album: a, cover: repo.coverOf(a)) }.buttonStyle(.plain)
						}
					}
					.padding(.horizontal, 20)
				}
			}
			.padding(.bottom, 24)
			// On iPad a readable column, not the whole width.
			.frame(maxWidth: 820)
			.frame(maxWidth: .infinity)
		}
		.background(alignment: .top) { backdrop }
		.background(Ink.bg.ignoresSafeArea())
		.toolbar(.hidden, for: .navigationBar)
		.refreshable { await load() }
		.sheet(isPresented: $creating) { NewAlbumView() }
		.sheet(isPresented: $joining) { JoinSheet().presentationDetents([.medium]) }
		.task { if repo.albums == nil { await load() } }
	}

	private var header: some View {
		HStack(spacing: 10) {
			Text("Álbuns").font(Type.title).foregroundStyle(Ink.text)
			Spacer()
			Menu {
				Button { creating = true } label: { Label("Novo álbum", systemImage: "plus.rectangle.on.rectangle") }
				Button { joining = true } label: { Label("Entrar com código", systemImage: "qrcode") }
			} label: {
				Image(systemName: "plus").font(.system(size: 20, weight: .bold)).foregroundStyle(Ink.text).frame(width: 44, height: 44)
			}
			.glassEffect(.regular.interactive(), in: Circle())
			.accessibilityLabel("Novo álbum ou entrar com código")
			if let me = repo.me {
				NavigationLink(value: Route.profile) {
					Avatar(person: Person(id: me.id, name: me.name, handle: me.handle, avatarURL: repo.account?.avatarURL ?? me.avatarURL), size: 44)
						.overlay(Circle().stroke(.white.opacity(0.5), lineWidth: 2))
				}
				.accessibilityLabel("Perfil")
			}
		}
		.padding(.horizontal, 20).padding(.top, 8)
	}

	private var chips: some View {
		ScrollView(.horizontal, showsIndicators: false) {
			GlassEffectContainer(spacing: 8) {
				HStack(spacing: 8) {
					chip("Todos", nil)
					ForEach([AlbumKind.trip, .wedding, .birthday, .dayOut, .nightOut], id: \.self) { chip(plural($0), $0) }
				}
			}
			.padding(.horizontal, 20)
		}
	}

	private func chip(_ title: String, _ kind: AlbumKind?) -> some View {
		let on = filter == kind
		return Button { withAnimation(.snappy) { filter = kind } } label: {
			Text(title).font(Type.text(14, on ? .bold : .semibold)).foregroundStyle(on ? Ink.bg : Ink.text)
				.padding(.horizontal, 16).frame(height: 36)
		}
		.buttonStyle(.plain)
		.background { if on { Capsule().fill(Ink.text) } }
		.glassEffect(on ? .identity : .regular.interactive(), in: Capsule())
		.frame(minHeight: 44)
		.accessibilityAddTraits(on ? .isSelected : [])
	}

	private func plural(_ k: AlbumKind) -> String {
		switch k {
		case .trip: "Viagens"
		case .wedding: "Casamentos"
		case .birthday: "Aniversários"
		case .dayOut: "Passeios"
		case .nightOut: "Baladas"
		default: k.label
		}
	}

	/// The featured cover, blurred live behind the page's top (real glass: no 24 px trick on iOS 26).
	private var backdrop: some View {
		Cover(kind: featured?.albumKind ?? .other, url: featured.flatMap(repo.coverOf), pixelSize: 300)
			.blur(radius: 50, opaque: true)
			.frame(height: 520)
			.overlay(LinearGradient(colors: [Ink.bg.opacity(0.2), Ink.bg], startPoint: .top, endPoint: .bottom))
			.ignoresSafeArea()
			.allowsHitTesting(false)
	}

	private func load() async {
		do { try await repo.loadHome(); error = nil } catch { self.error = repo.handle(error) }
	}
}

/// The big card: the cover with a "Dia N de M" pill, who's in, and a glass bar with the title and Abrir.
private struct FeaturedCard: View {
	let album: Album
	let cover: String?

	var body: some View {
		Cover(kind: album.albumKind, url: cover)
			.frame(height: 404)
			.overlay(alignment: .topLeading) {
				if let day = dayPill {
					HStack(spacing: 7) { Circle().fill(Ink.mint).frame(width: 8, height: 8); Text(day) }
						.font(Type.text(13, .bold)).foregroundStyle(Ink.text)
						.padding(.horizontal, 12).frame(height: 32)
						.glassEffect(.regular, in: Capsule())
						.padding(16)
				}
			}
			.overlay(alignment: .bottom) {
				HStack(spacing: 12) {
					VStack(alignment: .leading, spacing: 4) {
						Text(album.title).font(Type.display(30)).foregroundStyle(Ink.text).lineLimit(2)
						Text(subtitle).font(Type.text(14, .medium)).foregroundStyle(Ink.text.opacity(0.82)).lineLimit(1)
					}
					Spacer(minLength: 0)
					Text("Abrir").font(Type.text(16, .bold)).foregroundStyle(Ink.bg)
						.padding(.horizontal, 20).frame(height: 48).background(Ink.text, in: Capsule())
				}
				.padding(.leading, 18).padding(.trailing, 14).padding(.vertical, 16)
				.glassEffect(.regular, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
				.padding(12)
			}
			.clipShape(RoundedRectangle(cornerRadius: 32, style: .continuous))
			.shadow(color: .black.opacity(0.45), radius: 30, y: 24)
			.accessibilityElement(children: .combine)
	}

	private var dayPill: String? {
		guard album.albumKind == .trip, let s = Day(album.startsOn) else { return nil }
		let e = Day(album.endsOn ?? album.startsOn) ?? s
		guard let n = Trips.today(s, e) else { return nil }
		return "Dia \(n) de \(e - s + 1)"
	}

	private var subtitle: String {
		var parts = [album.albumKind.label]
		let r = Trips.range(Day(album.startsOn), Day(album.endsOn))
		if !r.isEmpty { parts.append(r) }
		parts.append(album.memberCount == 1 ? "1 pessoa" : "\(album.memberCount) pessoas")
		return parts.joined(separator: " · ")
	}
}

private struct SmallCard: View {
	let album: Album
	let cover: String?

	var body: some View {
		Cover(kind: album.albumKind, url: cover, pixelSize: 600)
			.frame(height: 190)
			.overlay(alignment: .bottomLeading) {
				VStack(alignment: .leading, spacing: 2) {
					Text(album.title).font(Type.text(15, .heavy)).foregroundStyle(Ink.text).lineLimit(1)
					Text(album.albumKind.label).font(Type.text(12, .medium)).foregroundStyle(Ink.text.opacity(0.85)).lineLimit(1)
				}
				.frame(maxWidth: .infinity, alignment: .leading)
				.padding(.horizontal, 12).padding(.vertical, 10)
				.glassEffect(.regular, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
				.padding(8)
			}
			.clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
			.accessibilityElement(children: .combine)
	}
}
