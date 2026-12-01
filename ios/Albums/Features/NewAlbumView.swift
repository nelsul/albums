import AlbumsKit
import SwiftUI

/// A new album: the kind, a name, where, and the dates (a trip has a start and an end).
struct NewAlbumView: View {
	@EnvironmentObject private var repo: Repo
	@Environment(\.dismiss) private var dismiss
	@State private var kind: AlbumKind = .trip
	@State private var title = ""
	@State private var place = ""
	@State private var start = Date()
	@State private var end = Calendar.current.date(byAdding: .day, value: 3, to: Date()) ?? Date()
	@State private var busy = false
	@State private var error: String?

	private let kinds: [AlbumKind] = [.trip, .wedding, .birthday, .dayOut, .nightOut]

	var body: some View {
		NavigationStack {
			Form {
				Section {
					Picker("Tipo", selection: $kind) {
						ForEach(kinds, id: \.self) { Text($0.label).tag($0) }
					}
					TextField(kind == .trip ? "Para onde? Ex.: Floripa" : "Nome do álbum", text: $title)
					TextField("Lugar (opcional)", text: $place)
				}
				Section {
					DatePicker(kind == .trip ? "Ida" : "Dia", selection: $start, displayedComponents: .date)
					if kind == .trip { DatePicker("Volta", selection: $end, in: start..., displayedComponents: .date) }
				} footer: {
					if kind == .trip { Text("Os dias da viagem viram os bilhetes do álbum: Dia 1, Dia 2…") }
				}
				if let error { Text(error).foregroundStyle(Ink.error) }
			}
			.environment(\.locale, Locale(identifier: "pt_BR"))
			.scrollContentBackground(.hidden)
			.background(Ink.bg.ignoresSafeArea())
			.navigationTitle("Novo álbum")
			.navigationBarTitleDisplayMode(.inline)
			.toolbar {
				ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { dismiss() } }
				ToolbarItem(placement: .confirmationAction) {
					Button("Criar", action: create).disabled(busy || title.trimmingCharacters(in: .whitespaces).isEmpty)
				}
			}
		}
	}

	private func create() {
		busy = true; error = nil
		let s = Day(start, in: .current).iso
		let e = kind == .trip ? Day(max(end, start), in: .current).iso : s
		Task {
			defer { busy = false }
			do {
				let a = try await API.createAlbum(NewAlbum(kind: kind, title: title.trimmingCharacters(in: .whitespaces), place: place.trimmingCharacters(in: .whitespaces), startsOn: s, endsOn: e))
				repo.albums = [a] + (repo.albums ?? [])
				dismiss()
				repo.path.append(.album(a.id))
			} catch { self.error = repo.handle(error) }
		}
	}
}

/// Joining with an album's code: a preview of the album, then in (invited or already in) or a request
/// the owner approves.
struct JoinSheet: View {
	@EnvironmentObject private var repo: Repo
	@Environment(\.dismiss) private var dismiss
	@State private var code = ""
	@State private var preview: InvitePreview?
	@State private var busy = false
	@State private var error: String?

	var body: some View {
		NavigationStack {
			VStack(alignment: .leading, spacing: 16) {
				Text("Peça o código para quem criou o álbum.").font(Type.body).foregroundStyle(Ink.muted)
				TextField("Código do álbum", text: $code)
					.textInputAutocapitalization(.characters).autocorrectionDisabled()
					.font(Type.text(22, .bold)).padding(.horizontal, 16).frame(height: 56)
					.background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
					.onChange(of: code) { _, _ in preview = nil }
				if let preview {
					HStack(spacing: 12) {
						Cover(kind: AlbumKind.of(preview.kind), url: preview.coverURL as String?, pixelSize: 200)
							.frame(width: 64, height: 64).clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
						VStack(alignment: .leading, spacing: 2) {
							Text(preview.title).font(Type.text(17, .bold))
							Text("de \(preview.owner.name) · \(preview.memberCount) pessoas").font(Type.small).foregroundStyle(Ink.muted)
						}
					}
				}
				if let error { Text(error).font(Type.label).foregroundStyle(Ink.error) }
				Spacer()
				Button { if preview == nil { look() } else { join() } } label: {
					Text(actionTitle)
						.font(Type.text(17, .bold)).foregroundStyle(Ink.bg)
						.frame(maxWidth: .infinity, minHeight: 54).background(Ink.text, in: Capsule())
				}
				.buttonStyle(.plain)
				.disabled(busy || code.count < 4)
			}
			.padding(20)
			.navigationTitle("Entrar com código")
			.navigationBarTitleDisplayMode(.inline)
			.toolbar { ToolbarItem(placement: .cancellationAction) { Button("Fechar") { dismiss() } } }
		}
	}

	private var actionTitle: String {
		guard let preview else { return "Ver álbum" }
		return preview.isMember || preview.isInvited ? "Entrar" : "Pedir para entrar"
	}

	private func look() {
		busy = true; error = nil
		Task {
			defer { busy = false }
			do { preview = try await API.invite(code) } catch { self.error = repo.handle(error) }
		}
	}

	private func join() {
		busy = true; error = nil
		Task {
			defer { busy = false }
			do {
				switch try await API.join(code) {
				case .joined(let a):
					repo.albums = [a] + (repo.albums ?? []).filter { $0.id != a.id }
					dismiss()
					repo.path.append(.album(a.id))
				case .requested:
					try? await repo.loadWaiting()
					dismiss()
				}
			} catch { self.error = repo.handle(error) }
		}
	}
}

/// Albums I'm invited to (accept or decline) and albums I asked to join (waiting for the owner).
struct WaitingCard: View {
	let preview: InvitePreview
	@EnvironmentObject private var repo: Repo
	@State private var busy = false

	var body: some View {
		VStack(alignment: .leading, spacing: 12) {
			HStack(spacing: 12) {
				Cover(kind: AlbumKind.of(preview.kind), url: preview.coverURL, pixelSize: 240)
					.frame(width: 64, height: 64).clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
				VStack(alignment: .leading, spacing: 3) {
					Text(preview.title).font(Type.text(17, .bold)).foregroundStyle(Ink.text).lineLimit(1)
					Text(preview.isInvited ? "\(preview.invitedBy?.name ?? preview.owner.name) te convidou" : "Esperando \(preview.owner.name) aprovar")
						.font(Type.small).foregroundStyle(Ink.muted).lineLimit(1)
				}
			}
			HStack(spacing: 10) {
				if preview.isInvited {
					button("Recusar", filled: false) { try await API.declineInvite(preview.albumID) }
					button("Aceitar", filled: true) {
						let a = try await API.acceptInvite(preview.albumID)
						repo.albums = [a] + (repo.albums ?? [])
					}
				} else {
					button("Cancelar pedido", filled: false) { try await API.withdrawRequest(preview.albumID) }
				}
			}
		}
		.padding(14)
		.glassEffect(.regular, in: RoundedRectangle(cornerRadius: 26, style: .continuous))
	}

	private func button(_ title: String, filled: Bool, _ work: @escaping () async throws -> Void) -> some View {
		Button {
			busy = true
			Task {
				defer { busy = false }
				try? await work()
				try? await repo.loadWaiting()
			}
		} label: {
			Text(title).font(Type.text(16, .bold)).foregroundStyle(filled ? Ink.bg : Ink.text)
				.frame(maxWidth: .infinity, minHeight: 48)
				.background(filled ? Ink.text : Color.white.opacity(0.1), in: Capsule())
		}
		.buttonStyle(.plain)
		.disabled(busy)
	}
}
