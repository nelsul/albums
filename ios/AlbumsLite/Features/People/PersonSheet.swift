import AlbumsKit
import SwiftUI

/// A person's card, opened from any avatar or name: their photo, name and @, and the one friendship
/// action that fits (add, accept, cancel, or undo). Friends live in the account service, so a friend
/// made here is a friend in Cotinha and Games Night too.
struct PersonSheet: View {
	@EnvironmentObject private var repo: Repo
	@Environment(\.dismiss) private var dismiss
	let person: Person
	let onProfile: () -> Void

	@State private var info: UserWithRelation?
	@State private var error: String?
	@State private var busy = false
	@State private var confirmUnfriend = false

	var body: some View {
		let name = info.flatMap { $0.name.isEmpty ? nil : $0.name } ?? (person.name.isEmpty ? "Alguém" : person.name)
		let handle = info?.handle.isEmpty == false ? info!.handle : person.handle
		VStack(spacing: 10) {
			Avatar(name: name, id: person.id, url: info?.avatarURL.isEmpty == false ? info!.avatarURL : person.avatarURL, size: 88)
				.padding(.top, 28)
			VStack(spacing: 2) {
				Text(name).font(.system(size: 24, weight: .heavy)).foregroundStyle(AppColors.text).multilineTextAlignment(.center)
				if !handle.isEmpty { Text("@\(handle)").font(Type.label).foregroundStyle(AppColors.muted) }
			}
			if let error { Text(error).font(Type.label).foregroundStyle(AppColors.error).multilineTextAlignment(.center) }
			actions
			Spacer(minLength: 0)
		}
		.padding(.horizontal, 16)
		.frame(maxWidth: .infinity, maxHeight: .infinity)
		.background(Color(hex: 0x16161C).ignoresSafeArea())
		.task {
			guard !person.handle.isEmpty else { return }
			async let people: Void = { try? await repo.loadPeople() }()
			do { info = try await People.byHandle(person.handle) } catch { self.error = repo.handle(error) }
			await people
		}
	}

	@ViewBuilder private var actions: some View {
		if person.handle.isEmpty {
			note("Essa pessoa ainda não escolheu um @, então ainda não dá para adicionar.")
		} else if let u = info {
			switch u.rel {
			case .me:
				PillButton(title: "Editar perfil") { dismiss(); onProfile() }
			case .none:
				PillButton(title: "Adicionar amigo", loading: busy) { act { try await repo.befriend(u.handle) } }
			case .requestReceived:
				let req = repo.requests.incoming.first { $0.user.id == u.id }
				note("Quer ser seu amigo.")
				PillButton(title: "Aceitar", enabled: req != nil, loading: busy) { if let req { act { try await repo.accept(req.id) } } }
				GhostButton(title: "Recusar") { if let req { act { try await repo.decline(req.id) } } }
			case .requestSent:
				let req = repo.requests.outgoing.first { $0.user.id == u.id }
				note("Pedido enviado. Quando aceitar, vocês viram amigos.")
				GhostButton(title: "Cancelar pedido", loading: busy) { if let req { act { try await repo.cancel(req.id) } } }
			case .friend:
				Label("Vocês são amigos", systemImage: "checkmark").font(Type.label).foregroundStyle(AppColors.live)
				if confirmUnfriend {
					GhostButton(title: "Toque de novo para desfazer", color: AppColors.error, loading: busy) { act { try await repo.unfriend(u.id) } }
				} else {
					GhostButton(title: "Desfazer amizade") { confirmUnfriend = true }
				}
			}
		} else if error == nil {
			note("Carregando…")
		}
	}

	private func note(_ s: String) -> some View {
		Text(s).font(.system(size: 13)).foregroundStyle(AppColors.muted).multilineTextAlignment(.center)
	}

	private func act(_ block: @escaping () async throws -> Void) {
		guard !busy else { return }
		busy = true; error = nil
		Task {
			defer { busy = false; confirmUnfriend = false }
			do {
				try await block()
				info = try await People.byHandle(person.handle)
			} catch { self.error = repo.handle(error) }
		}
	}
}

extension View {
	/// Shows a person's card over this screen while `person` is set.
	func personSheet(_ person: Binding<Person?>, onProfile: @escaping () -> Void) -> some View {
		sheet(item: person) { p in
			PersonSheet(person: p, onProfile: onProfile).presentationDetents([.height(380)])
		}
	}
}
