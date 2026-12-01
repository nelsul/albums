import AlbumsKit
import SwiftUI

/// A person's card, opened from any avatar or name: their photo, name and @, and the friendship action
/// that fits (add, accept, cancel, undo). Friends live in the account service.
struct PersonSheet: View {
	let person: Person
	/// The album's owner, on someone in it: "Remover do álbum" (it asks first). Nil anywhere else.
	var remove: (() -> Void)? = nil
	@EnvironmentObject private var repo: Repo
	@Environment(\.dismiss) private var dismiss
	@State private var info: UserWithRelation?
	@State private var error: String?
	@State private var busy = false
	@State private var confirmUnfriend = false

	var body: some View {
		let name = info.flatMap { $0.name.isEmpty ? nil : $0.name } ?? (person.name.isEmpty ? "Alguém" : person.name)
		let handle = info?.handle.isEmpty == false ? info!.handle : person.handle
		let photo = info?.avatarURL.isEmpty == false ? info!.avatarURL : person.avatarURL
		VStack(spacing: 12) {
			Avatar(person: Person(id: person.id, name: name, handle: handle, avatarURL: photo), size: 96).padding(.top, 30)
			Text(name).font(Type.display(28)).foregroundStyle(Ink.text).multilineTextAlignment(.center)
			if !handle.isEmpty { Text("@\(handle)").font(Type.label).foregroundStyle(Ink.muted) }
			if let error { Text(error).font(Type.label).foregroundStyle(Ink.error).multilineTextAlignment(.center) }
			actions.padding(.top, 6)
			if let remove {
				Button(role: .destructive) { dismiss(); remove() } label: {
					Label("Remover do álbum", systemImage: "person.badge.minus").font(Type.text(16, .semibold)).foregroundStyle(Ink.error)
						.frame(maxWidth: .infinity, minHeight: 48)
				}
				.buttonStyle(.plain)
			}
			Spacer(minLength: 0)
		}
		.padding(.horizontal, 20)
		.frame(maxWidth: .infinity, maxHeight: .infinity)
		.confirmationDialog("Desfazer amizade com \(name)?", isPresented: $confirmUnfriend, titleVisibility: .visible) {
			Button("Desfazer", role: .destructive) { if let u = info { act { try await repo.unfriend(u.id) } } }
		}
		.task {
			guard !person.handle.isEmpty else { return }
			async let people: Void = { try? await repo.loadPeople() }()
			do { info = try await People.byHandle(person.handle) } catch { if let msg = repo.handle(error) { self.error = msg } }
			await people
		}
	}

	@ViewBuilder private var actions: some View {
		if person.handle.isEmpty {
			note("Essa pessoa ainda não escolheu um @, então ainda não dá para adicionar.")
		} else if let u = info {
			switch u.rel {
			case .me:
				note("Este é você.")
			case .none:
				button("Adicionar amigo", filled: true) { _ = try await repo.befriend(u.handle) }
			case .requestReceived:
				let req = repo.requests.incoming.first { $0.user.id == u.id }
				note("Quer ser seu amigo.")
				HStack(spacing: 10) {
					button("Recusar", filled: false) { if let req { try await repo.decline(req.id) } }
					button("Aceitar", filled: true) { if let req { try await repo.accept(req.id) } }
				}
			case .requestSent:
				let req = repo.requests.outgoing.first { $0.user.id == u.id }
				note("Pedido enviado. Quando aceitar, vocês viram amigos.")
				button("Cancelar pedido", filled: false) { if let req { try await repo.cancel(req.id) } }
			case .friend:
				note("Vocês são amigos.")
				button("Desfazer amizade", filled: false) { confirmUnfriend = true }
			}
		} else if error == nil {
			ProgressView().padding()
		}
	}

	private func note(_ t: String) -> some View {
		Text(t).font(Type.text(14)).foregroundStyle(Ink.muted).multilineTextAlignment(.center)
	}

	private func button(_ title: String, filled: Bool, _ work: @escaping () async throws -> Void) -> some View {
		Button { act(work) } label: {
			Text(title).font(Type.text(16, .bold)).foregroundStyle(filled ? Ink.bg : Ink.text)
				.frame(maxWidth: .infinity, minHeight: 52)
				.background(filled ? Ink.text : Color.white.opacity(0.1), in: Capsule())
		}
		.buttonStyle(.plain)
		.disabled(busy)
	}

	private func act(_ work: @escaping () async throws -> Void) {
		busy = true; error = nil
		Task {
			defer { busy = false }
			do {
				try await work()
				if !person.handle.isEmpty { info = try? await People.byHandle(person.handle) }
			} catch { if let msg = repo.handle(error) { self.error = msg } }
		}
	}
}

extension View {
	/// Opens a person's card when `person` is set.
	func personSheet(_ person: Binding<Person?>) -> some View {
		sheet(item: person) { p in PersonSheet(person: p).presentationDetents([.medium]) }
	}
}
