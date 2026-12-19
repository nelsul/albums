import AlbumsKit
import SwiftUI

private let filters: [(AlbumKind?, String)] = [
	(nil, "Todos"), (.trip, "Viagens"), (.wedding, "Casamentos"), (.birthday, "Aniversários"), (.dayOut, "Rolês de dia"), (.nightOut, "Rolês de noite"),
	(.christmas, "Natal"),
]

/// The albums I'm in, as in Apple Invites: the featured one big, the others in a grid.
struct HomeView: View {
	@EnvironmentObject private var repo: Repo
	@EnvironmentObject private var uploader: Uploader
	@State private var filter: AlbumKind?
	@State private var error: String?
	@State private var joining = false
	@State private var busyID: String?

	var body: some View {
		let shown = (repo.albums ?? []).filter { filter == nil || $0.albumKind == filter }
		// The featured album: one happening now, else the newest event.
		let featured = shown.first(where: repo.happeningNow) ?? shown.first
		let others = shown.filter { $0.id != featured?.id }

		ZStack(alignment: .bottom) {
			Backdrop(kind: featured?.albumKind ?? .trip, url: featured.flatMap { repo.coverOf($0) })
			ScrollView {
				VStack(alignment: .leading, spacing: 0) {
					header
					filterRow
					if !repo.waiting.isEmpty {
						Text("Convites e pedidos").font(Type.heading).foregroundStyle(AppColors.text).padding(.leading, 16).padding(.top, 18).padding(.bottom, 6)
						ForEach(repo.waiting, id: \.albumID) { w in
							WaitingCard(preview: w, busy: busyID == w.albumID,
								accept: { answer(w.albumID, open: true) { _ = try await API.acceptInvite(w.albumID); try await repo.loadHome() } },
								decline: { answer(w.albumID) { if w.isInvited { try await API.declineInvite(w.albumID) } else { try await API.withdrawRequest(w.albumID) } } })
						}
					}
					if let error, repo.albums != nil {
						Text(error).font(Type.label).foregroundStyle(AppColors.error).padding(.horizontal, 16).padding(.vertical, 8)
					}
					if repo.albums == nil && error == nil {
						Text("Carregando…").font(Type.label).foregroundStyle(AppColors.muted).padding(24)
					} else if let error, repo.albums == nil {
						Text(error).font(Type.label).foregroundStyle(AppColors.error).padding(24)
					} else if let featured {
						FeaturedCard(album: featured, cover: repo.coverOf(featured)) { repo.path.append(.album(featured.id)) }
						if !others.isEmpty {
							Text("Outros álbuns").font(Type.heading).foregroundStyle(AppColors.text).padding(.leading, 16).padding(.top, 20).padding(.bottom, 10)
							LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 16) {
								ForEach(others) { a in
									SmallCard(album: a, cover: repo.coverOf(a)) { repo.path.append(.album(a.id)) }
								}
							}
							.padding(.horizontal, 16)
						}
					} else {
						empty
					}
				}
				.padding(.bottom, 120)
			}
			// Cut at the status bar, as on Android: cards never draw behind the clock.
			.clipped()
			.refreshable { await load() }

			Button { joining = true } label: {
				HStack(spacing: 8) {
					Image(systemName: "qrcode").font(.app(size: 16, weight: .semibold))
					Text("Entrar com código").font(.app(size: 14, weight: .semibold))
				}
				.foregroundStyle(AppColors.text)
				.padding(.horizontal, 20).frame(height: 52)
				.glass(Capsule())
			}
			.buttonStyle(.plain)
			.padding(.bottom, 8)
		}
		.task(id: uploader.arrivals) { await load() }
		.sheet(isPresented: $joining, onDismiss: { Task { try? await repo.loadWaiting() } }) {
			JoinSheet { id in
				joining = false
				Task { try? await repo.loadHome() }
				repo.path.append(.album(id))
			}
			.presentationDetents([.height(540)])
		}
		// Friend requests waiting show as a dot on my avatar. The account service being slow mustn't hold the albums.
		.task { try? await repo.loadPeople() }
	}

	/// Answering an invite or dropping a request, then the lists again.
	private func answer(_ id: String, open: Bool = false, _ action: @escaping () async throws -> Void) {
		busyID = id
		Task {
			defer { busyID = nil }
			do {
				try await action()
				try? await repo.loadWaiting()
				error = nil
				if open { repo.path.append(.album(id)) }
			} catch { self.error = repo.handle(error) }
		}
	}

	private func load() async {
		do { try await repo.loadHome(); error = nil } catch { self.error = repo.handle(error) }
	}

	private var header: some View {
		HStack(spacing: 8) {
			Text("Álbuns").font(.app(size: 28, weight: .heavy)).foregroundStyle(AppColors.text)
			Spacer()
			GlassIconButton(systemName: "bell", label: repo.unread > 0 ? "Notificações, \(repo.unread) novas" : "Notificações") { repo.path.append(.notifications) }
				.overlay(alignment: .topTrailing) {
					if repo.unread > 0 {
						Text(repo.unread > 9 ? "9+" : "\(repo.unread)").font(.system(size: 10, weight: .bold)).foregroundStyle(AppColors.pillInk)
							.frame(minWidth: 20, minHeight: 20).background(AppColors.error, in: Circle()).allowsHitTesting(false)
					}
				}
			GlassIconButton(systemName: "plus", label: "Novo álbum") { repo.path.append(.newAlbum) }
			Button { repo.path.append(.profile) } label: {
				Avatar(name: repo.me?.name ?? "", id: repo.me?.id ?? "", url: repo.me?.avatarURL ?? "", size: 40)
					.overlay(Circle().stroke(Color(argb: 0x8CFFFFFF), lineWidth: 2).frame(width: 44, height: 44))
					.frame(width: 44, height: 44)
					.overlay(alignment: .topTrailing) {
						if !repo.requests.incoming.isEmpty {
							Circle().fill(AppColors.error).frame(width: 10, height: 10).padding(2).background(AppColors.bg, in: Circle())
						}
					}
			}
			.buttonStyle(.plain)
			.accessibilityLabel(repo.requests.incoming.isEmpty ? "Perfil e amigos" : "Perfil e amigos, pedidos de amizade esperando")
		}
		.padding(.horizontal, 16).padding(.top, 6)
	}

	private var filterRow: some View {
		ScrollView(.horizontal, showsIndicators: false) {
			HStack(spacing: 8) {
				ForEach(filters, id: \.1) { kind, label in
					let on = filter == kind
					Button { filter = kind } label: {
						// A 36 pt chip in a 44 pt touch area.
						Text(label).font(Type.label)
							.foregroundStyle(on ? AppColors.pillInk : AppColors.text)
							.padding(.horizontal, 14).padding(.vertical, 6).frame(minHeight: 36)
							.background(on ? AnyShapeStyle(AppColors.pill) : AnyShapeStyle(AppColors.glass), in: Capsule())
							.overlay(Capsule().stroke(on ? .clear : AppColors.glassLine, lineWidth: 1))
							.frame(minHeight: 44).contentShape(Rectangle())
					}
					.buttonStyle(.plain)
				}
			}
			.padding(.horizontal, 16)
		}
		.padding(.top, 8)
	}

	private var empty: some View {
		VStack(spacing: 8) {
			Text(filter == nil ? "Nenhum álbum ainda" : "Nenhum álbum deste tipo").font(Type.title).foregroundStyle(AppColors.text)
			Text("Crie um álbum ou entre num com o código que te mandaram.").font(Type.body).foregroundStyle(AppColors.muted).multilineTextAlignment(.center)
			PillButton(title: "Criar álbum") { repo.path.append(.newAlbum) }.padding(.top, 12)
		}
		.frame(maxWidth: .infinity).padding(.horizontal, 24).padding(.vertical, 48)
	}
}

/// An album I'm not in yet: invited (accept or decline) or asked to join (waiting for the owner). Only its
/// cover, name and owner show until then.
private struct WaitingCard: View {
	let preview: InvitePreview
	let busy: Bool
	let accept: () -> Void
	let decline: () -> Void

	var body: some View {
		let w = preview
		let who = w.isInvited ? (w.invitedBy ?? w.owner) : w.owner
		VStack(spacing: 10) {
			HStack(spacing: 12) {
				Cover(kind: AlbumKind.of(w.kind), url: w.coverURL, pixelSize: 192)
					.frame(width: 64, height: 64).clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
				VStack(alignment: .leading, spacing: 4) {
					Text(w.title).font(.app(size: 16, weight: .bold)).foregroundStyle(AppColors.text).lineLimit(1)
					HStack(spacing: 6) {
						Avatar(name: who.name, id: who.id, url: who.avatarURL, size: 20)
						Text(w.isInvited ? "\(who.name.isEmpty ? "Alguém" : who.name) te convidou" : "Esperando \(w.owner.name.isEmpty ? "o dono" : w.owner.name) aprovar")
							.font(Type.small).foregroundStyle(AppColors.muted).lineLimit(2)
					}
				}
				Spacer(minLength: 0)
			}
			HStack(spacing: 8) {
				if w.isInvited {
					SecondaryPill(title: "Recusar", enabled: !busy, action: decline)
					PillButton(title: "Aceitar", loading: busy, action: accept)
				} else {
					SecondaryPill(title: "Cancelar pedido", enabled: !busy, action: decline)
				}
			}
		}
		.padding(10)
		.glass(RoundedRectangle(cornerRadius: 22, style: .continuous))
		.padding(.horizontal, 16).padding(.vertical, 5)
	}
}

private struct SecondaryPill: View {
	let title: String
	var enabled = true
	let action: () -> Void

	var body: some View {
		Button(action: action) {
			Text(title).font(.app(size: 14, weight: .semibold)).foregroundStyle(AppColors.text)
				.frame(maxWidth: .infinity, minHeight: 50).background(AppColors.field, in: Capsule())
		}
		.buttonStyle(.plain).disabled(!enabled)
	}
}

private struct FeaturedCard: View {
	let album: Album
	let cover: String?
	let open: () -> Void
	private var look: AlbumPalette { .of(album.albumKind) }

	var body: some View {
		let start = Day(album.startsOn), end = Day(album.endsOn ?? album.startsOn)
		let day = Trips.today(start, end)
		Button(action: open) {
			Cover(kind: album.albumKind, url: cover)
				.frame(height: 296)
				.overlay(alignment: .topLeading) {
					if let day {
						HStack(spacing: 6) {
							Circle().fill(AppColors.live).frame(width: 8, height: 8)
							Text(start != nil && end != start ? "Dia \(day) de \(Trips.days(start, end).count)" : "Hoje").font(Type.small).foregroundStyle(AppColors.text)
						}
						.padding(.horizontal, 10).frame(height: 28).glass(Capsule()).padding(album.albumKind == .other ? 12 : 18)
					}
				}
				.overlay(alignment: .bottom) {
					HStack {
						VStack(alignment: .leading, spacing: 2) {
							Text(album.title).font(look.display(24))
								.foregroundStyle(LinearGradient(colors: look.titleFill ?? [AppColors.text], startPoint: .top, endPoint: .bottom))
								.shadow(color: look.glow ?? .clear, radius: look.glow == nil ? 0 : 6)
								.lineLimit(1)
							Text([album.albumKind.label, Trips.range(start, Day(album.endsOn)), "\(album.memberCount) \(album.memberCount == 1 ? "pessoa" : "pessoas")"]
								.filter { !$0.isEmpty }.joined(separator: " · "))
								.font(Type.small).foregroundStyle(AppColors.muted).lineLimit(1)
						}
						Spacer(minLength: 10)
						Text("Abrir").font(.app(size: 14, weight: .semibold)).foregroundStyle(AppColors.pillInk)
							.padding(.horizontal, 16).frame(height: 44).background(AppColors.pill, in: Capsule())
					}
					.padding(.leading, 14).padding(.trailing, 10).padding(.vertical, 10)
					.glass(RoundedRectangle(cornerRadius: 20, style: .continuous))
					// Clear of the kind's frame.
					.padding(album.albumKind == .other ? 10 : 16)
				}
				.clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
				.kindFrame(album.albumKind, radius: 28)
		}
		.buttonStyle(.plain)
		.padding(.horizontal, 16).padding(.top, 14)
		.accessibilityLabel("Abrir \(album.title)")
	}
}

private struct SmallCard: View {
	let album: Album
	let cover: String?
	let open: () -> Void
	private var look: AlbumPalette { .of(album.albumKind) }

	var body: some View {
		Button(action: open) {
			Cover(kind: album.albumKind, url: cover, pixelSize: 480)
				.frame(height: 140)
				.overlay(alignment: .bottom) {
					VStack(alignment: .leading, spacing: 0) {
						Text(album.title).font(look.face == .system ? .app(size: 15, weight: .bold) : look.display(15))
							.foregroundStyle(LinearGradient(colors: look.titleFill ?? [AppColors.text], startPoint: .top, endPoint: .bottom))
							.shadow(color: look.glow ?? .clear, radius: look.glow == nil ? 0 : 4)
							.lineLimit(1)
						Text(album.albumKind.label).font(look.label(12, .semibold)).foregroundStyle(album.albumKind == .other ? AppColors.muted : look.pick)
					}
					.frame(maxWidth: .infinity, alignment: .leading)
					.padding(.horizontal, 10).padding(.vertical, 8)
					.glass(RoundedRectangle(cornerRadius: 14, style: .continuous))
					.padding(album.albumKind == .other ? 6 : 9)
				}
				.clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
				.kindFrame(album.albumKind, radius: 20, small: true)
		}
		.buttonStyle(.plain)
		.accessibilityLabel("Abrir \(album.title)")
	}
}

/// Joining an album with its code: type it, see which album it is, then ask the owner (or join, when invited).
struct JoinSheet: View {
	@EnvironmentObject private var repo: Repo
	@Environment(\.dismiss) private var dismiss
	let onJoined: (String) -> Void
	@State private var code = ""
	@State private var preview: InvitePreview?
	@State private var busy = false
	@State private var error: String?
	@FocusState private var focused: Bool

	var body: some View {
		VStack(alignment: .leading, spacing: 12) {
			HStack {
				Text("Entrar com código").font(.app(size: 22, weight: .heavy)).foregroundStyle(AppColors.text)
				Spacer()
				GlassIconButton(systemName: "xmark", label: "Fechar") { dismiss() }
			}
			if let p = preview {
				// Outside, only the cover, the name and the owner.
				Cover(kind: AlbumKind.of(p.kind), url: p.coverURL, pixelSize: 720)
					.frame(height: 150).clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
				HStack(spacing: 12) {
					Avatar(name: p.owner.name, id: p.owner.id, url: p.owner.avatarURL, size: 44)
					VStack(alignment: .leading, spacing: 2) {
						Text(p.title).font(Type.heading).foregroundStyle(AppColors.text)
						Text("\(AlbumKind.of(p.kind).label) de \(p.owner.name.isEmpty ? "alguém" : p.owner.name) · \(p.memberCount) \(p.memberCount == 1 ? "pessoa" : "pessoas")")
							.font(Type.small).foregroundStyle(AppColors.muted)
					}
				}
				if let error { Text(error).font(Type.label).foregroundStyle(AppColors.error) }
				if p.isMember {
					PillButton(title: "Abrir álbum") { onJoined(p.albumID) }
				} else if p.isInvited {
					PillButton(title: "Aceitar convite", loading: busy, action: join)
				} else if p.isRequested {
					Text("Pedido enviado. \(p.owner.name.isEmpty ? "O dono" : p.owner.name) precisa aprovar sua entrada; você recebe uma notificação.")
						.font(.app(size: 14)).foregroundStyle(AppColors.text).fixedSize(horizontal: false, vertical: true)
					PillButton(title: "Ok") { dismiss() }
					Button("Cancelar pedido", action: withdraw).font(Type.label).foregroundStyle(AppColors.muted).frame(maxWidth: .infinity).touchTarget().disabled(busy)
				} else {
					PillButton(title: "Pedir para entrar", loading: busy, action: join)
					Text("\(p.owner.name.isEmpty ? "Quem criou o álbum" : p.owner.name) aprova quem entra. Quem entra vê e envia fotos.")
						.font(.app(size: 12)).foregroundStyle(AppColors.faint).frame(maxWidth: .infinity).multilineTextAlignment(.center)
				}
			} else {
				VStack(alignment: .leading, spacing: 4) {
					Text("Código do convite").font(Type.small).foregroundStyle(AppColors.muted)
					TextField("", text: $code)
						.font(.app(size: 22, weight: .heavy)).kerning(3).foregroundStyle(AppColors.text)
						.textInputAutocapitalization(.characters).autocorrectionDisabled()
						.submitLabel(.go).onSubmit(look)
						.focused($focused)
						.onChange(of: code) { v in if v.count > 12 || v != v.uppercased() { code = String(v.uppercased().prefix(12)) } }
				}
				.padding(.horizontal, 14).padding(.vertical, 10)
				.background(AppColors.field, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
				if let error { Text(error).font(Type.label).foregroundStyle(AppColors.error) }
				PillButton(title: "Ver álbum", enabled: code.count >= 6, loading: busy, action: look)
			}
			Spacer(minLength: 0)
		}
		.padding(20)
		.frame(maxWidth: .infinity, maxHeight: .infinity)
		.background(Color(hex: 0x16161C).ignoresSafeArea())
		.onAppear { focused = true }
	}

	private func look() {
		guard !busy, code.count >= 6 else { return }
		busy = true; error = nil
		Task {
			defer { busy = false }
			do { preview = try await API.invite(code) } catch { self.error = repo.handle(error) }
		}
	}

	private func join() {
		guard let p = preview else { return }
		busy = true; error = nil
		Task {
			defer { busy = false }
			do {
				switch try await API.join(code) {
				case .joined: onJoined(p.albumID)
				case .requested(let r): preview = r
				}
			} catch { self.error = repo.handle(error) }
		}
	}

	private func withdraw() {
		guard var p = preview else { return }
		busy = true; error = nil
		Task {
			defer { busy = false }
			do { try await API.withdrawRequest(p.albumID); p.state = ""; preview = p } catch { self.error = repo.handle(error) }
		}
	}
}
