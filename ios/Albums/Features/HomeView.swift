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
	@State private var loaded = false
	@State private var allWaiting = false
	/// Scrolled: the cards pass under the clock, so a bar covers it (at the top the cover shows there).
	@State private var scrolled = false

	var body: some View {
		// Worked out once per redraw (they were computed again for every card: `others` asked for the
		// featured album once per album).
		let shown = (repo.albums ?? []).filter { filter == nil || $0.albumKind == filter }
		let featured = shown.first(where: repo.happeningNow) ?? shown.first
		let others = shown.filter { $0.id != featured?.id }
		ScrollView {
			VStack(alignment: .leading, spacing: 0) {
				header
				chips.padding(.top, 14)
				if let error, repo.albums != nil {
					Text(error).font(Type.label).foregroundStyle(Ink.error).padding(.horizontal, 20).padding(.top, 12)
				}
				if !repo.waiting.isEmpty { waitingList }
				if let a = featured {
					NavigationLink(value: Route.album(a.id)) { FeaturedCard(album: a, cover: repo.coverOf(a)) }
						.buttonStyle(.plain)
						.padding(.horizontal, 20).padding(.top, 18)
				} else if repo.albums == nil {
					status
				} else if filter != nil {
					Text("Nenhum álbum desse tipo ainda.").font(Type.body).foregroundStyle(Ink.muted).padding(20)
				} else {
					EmptyHome(create: { creating = true }, join: { joining = true }).padding(.horizontal, 20).padding(.top, 18)
				}
				if !others.isEmpty {
					Text("Outros álbuns").font(Type.heading).foregroundStyle(Ink.text).padding(.horizontal, 20).padding(.top, 26).padding(.bottom, 12)
						.accessibilityAddTraits(.isHeader)
					LazyVGrid(columns: [GridItem(.adaptive(minimum: 160, maximum: 260), spacing: 12)], spacing: 18) {
						ForEach(others) { a in
							NavigationLink(value: Route.album(a.id)) { SmallCard(album: a, cover: repo.coverOf(a)) }.buttonStyle(.plain)
						}
					}
					.padding(.horizontal, 20)
				}
			}
			// Clear of the tab bar, even minimized.
			.padding(.bottom, 100)
			// On iPad a readable column, not the whole width.
			.frame(maxWidth: 820)
			.frame(maxWidth: .infinity)
		}
		.onScrollGeometryChange(for: Bool.self) { $0.contentOffset.y + $0.contentInsets.top > 8 } action: { _, now in scrolled = now }
		.background(alignment: .top) { backdrop(featured) }
		.background(Ink.bg.ignoresSafeArea())
		// Cards scrolling up fade under the clock instead of running into it.
		.overlay(alignment: .top) {
			// The status bar's height plus a fade (a fixed height that ignores the safe area stays that
			// height: 14 pt covered nothing).
			Color.clear.frame(height: 22)
				.background(alignment: .top) {
					LinearGradient(stops: [.init(color: Ink.bg, location: 0), .init(color: Ink.bg, location: 0.7), .init(color: Ink.bg.opacity(0), location: 1)],
						startPoint: .top, endPoint: .bottom)
						.ignoresSafeArea(edges: .top)
				}
				.opacity(scrolled ? 1 : 0)
				.animation(.easeOut(duration: 0.2), value: scrolled)
				.allowsHitTesting(false).accessibilityHidden(true)
		}
		.toolbar(.hidden, for: .navigationBar)
		.refreshable { await load() }
		.sheet(isPresented: $creating) { NewAlbumView() }
		.sheet(isPresented: $joining) { JoinSheet().presentationDetents([.medium]) }
		// Once per launch: what the last launch saw shows meanwhile. Marked done only when it worked, so a
		// load cut short (an album opened at once) runs again when the home shows.
		.task { if !loaded { await load() } }
	}

	/// Loading the first time, or why it didn't load, with a way to try again.
	@ViewBuilder private var status: some View {
		if let error {
			VStack(spacing: 14) {
				Image(systemName: "wifi.exclamationmark").font(.system(size: 34, weight: .semibold)).foregroundStyle(Ink.muted)
				Text(error).font(Type.body).foregroundStyle(Ink.text).multilineTextAlignment(.center)
				Button { Task { await load() } } label: {
					Text("Tentar de novo").font(Type.text(16, .bold)).foregroundStyle(Ink.bg).padding(.horizontal, 22).frame(minHeight: 48).background(Ink.text, in: Capsule())
				}
				.buttonStyle(.plain)
			}
			.frame(maxWidth: .infinity).padding(.horizontal, 32).padding(.top, 60)
		} else {
			ProgressView().tint(Ink.text).controlSize(.large).frame(maxWidth: .infinity).padding(.top, 80)
				.accessibilityLabel("Carregando os álbuns")
		}
	}

	/// Invites and requests: two at most, then "Ver todos" (a long list pushed the albums off screen).
	private var waitingList: some View {
		let list = allWaiting ? repo.waiting : Array(repo.waiting.prefix(2))
		return VStack(alignment: .leading, spacing: 0) {
			HStack(alignment: .firstTextBaseline) {
				Text("Convites e pedidos").font(Type.heading).foregroundStyle(Ink.text).accessibilityAddTraits(.isHeader)
				Spacer()
				if repo.waiting.count > 2 {
					Button(allWaiting ? "Ver menos" : "Ver todos (\(repo.waiting.count))") { withAnimation(.snappy) { allWaiting.toggle() } }
						.font(Type.text(14, .semibold)).foregroundStyle(Ink.text).frame(minHeight: 44)
				}
			}
			.padding(.horizontal, 20).padding(.top, 22).padding(.bottom, 6)
			VStack(spacing: 12) { ForEach(list, id: \.albumID) { WaitingCard(preview: $0) } }.padding(.horizontal, 20)
		}
	}

	private var header: some View {
		HStack(spacing: 10) {
			Text("Álbuns").font(Type.title).foregroundStyle(Ink.text)
				// Never broken mid-word at the biggest text sizes: it shrinks instead.
				.lineLimit(1).minimumScaleFactor(0.5)
				.accessibilityAddTraits(.isHeader)
			Spacer()
			Menu {
				Button { creating = true } label: { Label("Novo álbum", systemImage: "plus.rectangle.on.rectangle") }
				Button { joining = true } label: { Label("Entrar com código", systemImage: "ticket") }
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
					chip("Tudo", nil)
					ForEach([AlbumKind.trip, .wedding, .birthday, .dayOut, .nightOut, .christmas], id: \.self) { chip(plural($0), $0) }
				}
			}
			.padding(.horizontal, 20)
		}
	}

	/// A 36 pt chip in a 44 pt touch area.
	private func chip(_ title: String, _ kind: AlbumKind?) -> some View {
		let on = filter == kind
		return Button { withAnimation(.snappy) { filter = kind } } label: {
			Text(title).font(Type.text(14, on ? .bold : .semibold, maxScale: 1.4)).foregroundStyle(on ? Ink.bg : Ink.text).lineLimit(1)
				.padding(.horizontal, 16).frame(minHeight: 36)
				.background { if on { Capsule().fill(Ink.text) } }
				.glassEffect(on ? .identity : .regular.interactive(), in: Capsule())
				.frame(minHeight: 44)
				.contentShape(Rectangle())
		}
		.buttonStyle(.plain)
		.accessibilityAddTraits(on ? .isSelected : [])
	}

	/// The chips name the kinds the way the albums do ("Rolê de dia" → "Rolês de dia").
	private func plural(_ k: AlbumKind) -> String {
		switch k {
		case .trip: "Viagens"
		case .wedding: "Casamentos"
		case .birthday: "Aniversários"
		case .dayOut: "Rolês de dia"
		case .nightOut: "Rolês de noite"
		case .christmas: "Natal"
		default: k.label
		}
	}

	/// The featured cover behind the page's top: a small version blurred once (and cached), not a live
	/// blur recomposed on every frame. Darker at the top, so the white title reads over a light cover.
	private func backdrop(_ featured: Album?) -> some View {
		BlurredCover(kind: featured?.albumKind ?? .other, url: featured.flatMap(repo.coverOf))
			.frame(height: 520)
			.overlay(LinearGradient(stops: [.init(color: Ink.bg.opacity(0.55), location: 0), .init(color: Ink.bg.opacity(0.3), location: 0.3), .init(color: Ink.bg, location: 1)],
				startPoint: .top, endPoint: .bottom))
			.ignoresSafeArea()
			.allowsHitTesting(false)
			.accessibilityHidden(true)
	}

	private func load() async {
		do { try await repo.loadHome(); error = nil; loaded = true } catch { if let msg = repo.handle(error) { self.error = msg } }
	}
}

/// No albums yet: the two ways in, big (the first launch matters most).
private struct EmptyHome: View {
	let create: () -> Void
	let join: () -> Void

	var body: some View {
		VStack(alignment: .leading, spacing: 14) {
			Text("Seu primeiro álbum").font(Type.display(28)).foregroundStyle(Ink.text).accessibilityAddTraits(.isHeader)
			Text("Crie um álbum para a próxima viagem, casamento ou rolê, ou entre no de alguém com o código que te mandaram.")
				.font(Type.body).foregroundStyle(Ink.muted).fixedSize(horizontal: false, vertical: true)
			Button(action: create) {
				Label("Criar álbum", systemImage: "plus").font(Type.text(17, .bold)).foregroundStyle(Ink.bg)
					.frame(maxWidth: .infinity, minHeight: 52).background(Ink.text, in: Capsule())
			}
			.buttonStyle(.plain)
			Button(action: join) {
				Label("Entrar com código", systemImage: "ticket").font(Type.text(17, .semibold)).foregroundStyle(Ink.text)
					.frame(maxWidth: .infinity, minHeight: 52)
			}
			.buttonStyle(.plain)
			.glassEffect(.regular.interactive(), in: Capsule())
		}
		.padding(22)
		.background(kindGradient(.trip).opacity(0.35), in: RoundedRectangle(cornerRadius: 32, style: .continuous))
		.glassEffect(.regular, in: RoundedRectangle(cornerRadius: 32, style: .continuous))
	}
}

/// The big card: the cover with a "Dia N de M" pill, who's in, and a glass bar with the title and Abrir.
private struct FeaturedCard: View {
	let album: Album
	let cover: String?
	@Environment(\.dynamicTypeSize) private var typeSize

	var body: some View {
		Cover(kind: album.albumKind, url: cover)
			.frame(height: 404)
			.overlay(alignment: .topLeading) {
				if let day = dayPill {
					HStack(spacing: 7) { Circle().fill(Ink.mint).frame(width: 8, height: 8); Text(day) }
						.font(Type.text(13, .bold)).foregroundStyle(Ink.text)
						.padding(.horizontal, 12).frame(height: 32)
						.glassEffect(.regular, in: Capsule())
						.padding(album.albumKind == .other ? 16 : 22)
				}
			}
			.overlay(alignment: .bottom) {
				HStack(spacing: 12) {
					VStack(alignment: .leading, spacing: 4) {
						Text(album.title).font(look.display(30))
							.foregroundStyle(LinearGradient(colors: look.titleFill ?? [Ink.text], startPoint: .top, endPoint: .bottom))
							.shadow(color: look.glow ?? .clear, radius: look.glow == nil ? 0 : 8)
							.lineLimit(typeSize.isAccessibilitySize ? 3 : 2).minimumScaleFactor(0.75)
						Text(subtitle).font(Type.text(14, .medium)).foregroundStyle(Ink.text.opacity(0.82)).lineLimit(2).minimumScaleFactor(0.85)
					}
					Spacer(minLength: 0)
					// The whole card opens the album: at the biggest text sizes the button gives its room to the title.
					if !typeSize.isAccessibilitySize {
						Text("Abrir").font(Type.text(16, .bold, maxScale: 1.3)).foregroundStyle(Ink.bg).fixedSize()
							.padding(.horizontal, 20).frame(height: 48).background(Ink.text, in: Capsule())
							.accessibilityHidden(true)
					}
				}
				.padding(.leading, 18).padding(.trailing, 14).padding(.vertical, 16)
				.glassEffect(.regular, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
				// Clear of the kind's frame.
				.padding(album.albumKind == .other ? 12 : 18)
			}
			.clipShape(RoundedRectangle(cornerRadius: 32, style: .continuous))
			.kindFrame(album.albumKind, radius: 32)
			// The shadow of a plain shape behind (a shadow on the clipped card is drawn off screen).
			.background(RoundedRectangle(cornerRadius: 32, style: .continuous).fill(Ink.bg).shadow(color: .black.opacity(0.45), radius: 30, y: 24))
			.accessibilityElement(children: .ignore)
			.accessibilityLabel([album.title, subtitle, dayPill].compactMap { $0 }.joined(separator: ", "))
			.accessibilityHint("Abre o álbum")
			.accessibilityAddTraits(.isButton)
	}

	private var look: Palette { .of(album.albumKind) }

	private var dayPill: String? {
		guard album.albumKind == .trip, let s = Day(album.startsOn) else { return nil }
		let e = Day(album.endsOn ?? album.startsOn) ?? s
		guard let n = Trips.today(s, e) else { return nil }
		return "Dia \(n) de \(e - s + 1)"
	}

	/// The dates and who's in (the kind shows in the look and the chips).
	private var subtitle: String {
		var parts: [String] = []
		let r = Trips.range(Day(album.startsOn), Day(album.endsOn))
		if !r.isEmpty { parts.append(r) }
		parts.append(album.memberCount == 1 ? "1 pessoa" : "\(album.memberCount) pessoas")
		return parts.joined(separator: " · ")
	}
}

private struct SmallCard: View {
	let album: Album
	let cover: String?
	private var look: Palette { .of(album.albumKind) }

	var body: some View {
		Cover(kind: album.albumKind, url: cover, pixelSize: 600)
			.frame(height: 190)
			.overlay(alignment: .bottomLeading) {
				VStack(alignment: .leading, spacing: 2) {
					Text(album.title).font(look.face == .grotesque ? Type.text(15, .heavy) : look.display(16))
						.foregroundStyle(LinearGradient(colors: look.titleFill ?? [Ink.text], startPoint: .top, endPoint: .bottom))
						.shadow(color: look.glow ?? .clear, radius: look.glow == nil ? 0 : 5)
						.lineLimit(2).minimumScaleFactor(0.85)
					Text(album.albumKind.label).font(look.label(12, .semibold)).foregroundStyle(album.albumKind == .other ? Ink.text.opacity(0.85) : look.pick).lineLimit(1)
				}
				.frame(maxWidth: .infinity, alignment: .leading)
				.padding(.horizontal, 12).padding(.vertical, 10)
				.glassEffect(.regular, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
				.padding(album.albumKind == .other ? 8 : 11)
			}
			.clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
			.kindFrame(album.albumKind, radius: 26, small: true)
			.accessibilityElement(children: .combine)
	}
}
