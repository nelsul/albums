import AlbumsKit
import SwiftUI

/// Friends: requests waiting for me first, then a search by @ to add someone, my friends, and the
/// requests I sent. Tapping anyone opens their card.
struct FriendsView: View {
	@EnvironmentObject private var repo: Repo
	@Environment(\.dismiss) private var dismiss
	@State private var query = ""
	@State private var results: [UserWithRelation]?
	@State private var searchAgain = 0
	@State private var error: String?
	@State private var open: Person?

	var body: some View {
		let q = Handles.clean(query)
		VStack(spacing: 0) {
			HStack {
				GlassIconButton(systemName: "chevron.left", label: "Voltar") { dismiss() }
				Spacer()
				Text("Amigos").font(Type.heading).foregroundStyle(AppColors.text)
				Spacer()
				ShareLink(item: shareText) {
					Image(systemName: "square.and.arrow.up").font(.system(size: 17, weight: .semibold)).foregroundStyle(AppColors.text)
						.frame(width: 44, height: 44).glass(Circle())
				}
				.accessibilityLabel("Compartilhar meu @")
			}
			.padding(.horizontal, 16).padding(.vertical, 6)

			HStack(spacing: 10) {
				Image(systemName: "magnifyingglass").font(.system(size: 16)).foregroundStyle(AppColors.muted)
				TextField("", text: $query, prompt: Text("Buscar pelo @").foregroundColor(AppColors.faint))
					.font(Type.body).foregroundStyle(AppColors.text)
					.textInputAutocapitalization(.never).autocorrectionDisabled().submitLabel(.search)
				if !query.isEmpty {
					Button { query = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(AppColors.muted).touchTarget() }
						.accessibilityLabel("Limpar")
				}
			}
			.padding(.horizontal, 14).frame(height: 48)
			.background(AppColors.field, in: Capsule())
			.padding(.horizontal, 16).padding(.vertical, 8)

			if let error { Text(error).font(Type.label).foregroundStyle(AppColors.error).padding(.horizontal, 20).padding(.vertical, 4) }

			ScrollView {
				LazyVStack(alignment: .leading, spacing: 0) {
					if q.count >= 2 {
						if let found = results {
							if found.isEmpty { hint("Ninguém com um @ começando por “\(q)”.") }
							ForEach(found) { u in
								PersonRow(person: u.person, tap: { open = u.person }) { searchAction(u) }
							}
						} else {
							hint("Buscando…")
						}
					} else {
						if !repo.requests.incoming.isEmpty {
							section("Pedidos de amizade")
							ForEach(repo.requests.incoming) { r in
								PersonRow(person: r.user, tap: { open = r.user }) {
									SmallPill(title: "Aceitar") { act { try await repo.accept(r.id) } }
									SmallPill(title: "Recusar", light: false) { act { try await repo.decline(r.id) } }
								}
							}
						}
						section(repo.friends.map { $0.isEmpty ? "Amigos" : "Amigos · \($0.count)" } ?? "Amigos")
						if let list = repo.friends {
							if list.isEmpty { hint("Nenhum amigo ainda. Busque alguém pelo @, ou toque numa pessoa num álbum.") }
							ForEach(list) { f in PersonRow(person: f, tap: { open = f }) { EmptyView() } }
						} else {
							hint("Carregando…")
						}
						if !repo.requests.outgoing.isEmpty {
							section("Pedidos enviados")
							ForEach(repo.requests.outgoing) { r in
								PersonRow(person: r.user, tap: { open = r.user }) {
									SmallPill(title: "Cancelar", light: false) { act { try await repo.cancel(r.id) } }
								}
							}
						}
					}
				}
				.padding(.bottom, 40)
			}
		}
		.background(AppColors.bg.ignoresSafeArea())
		.task { do { try await repo.loadPeople() } catch { self.error = repo.handle(error) } }
		.task(id: "\(q)|\(searchAgain)") {
			guard q.count >= 2 else { results = nil; return }
			try? await Task.sleep(nanoseconds: 300_000_000)
			guard !Task.isCancelled else { return }
			do { results = try await People.search(q) } catch { self.error = repo.handle(error) }
		}
		.personSheet(Binding(get: { open }, set: { open = $0; if $0 == nil { searchAgain += 1 } })) { repo.path.removeLast() }
	}

	private var shareText: String {
		let h = repo.account?.handle ?? ""
		return h.isEmpty ? "Me adiciona no Albums!" : "Me adiciona no Albums: @\(h)"
	}

	@ViewBuilder private func searchAction(_ u: UserWithRelation) -> some View {
		switch u.rel {
		case .none: SmallPill(title: "Adicionar") { act { try await repo.befriend(u.handle) } }
		case .requestReceived:
			SmallPill(title: "Aceitar") {
				if let r = repo.requests.incoming.first(where: { $0.user.id == u.id }) { act { try await repo.accept(r.id) } } else { open = u.person }
			}
		case .requestSent: Tag(text: "Pedido enviado")
		case .friend: Tag(text: "Amigos")
		case .me: Tag(text: "Você")
		}
	}

	private func act(_ block: @escaping () async throws -> Void) {
		error = nil
		Task {
			do { try await block(); searchAgain += 1 } catch { self.error = repo.handle(error) }
		}
	}

	private func section(_ s: String) -> some View {
		Text(s).font(Type.label).foregroundStyle(AppColors.muted).padding(.horizontal, 16).padding(.top, 18).padding(.bottom, 4)
	}

	private func hint(_ s: String) -> some View {
		Text(s).font(.system(size: 13)).foregroundStyle(AppColors.muted).padding(.horizontal, 16).padding(.vertical, 10)
	}
}

/// A person in a list: avatar, name, @, and an action at the end.
struct PersonRow<Trailing: View>: View {
	let person: Person
	let tap: () -> Void
	@ViewBuilder let trailing: () -> Trailing

	var body: some View {
		HStack(spacing: 12) {
			Button(action: tap) {
				HStack(spacing: 12) {
					Avatar(name: person.name, id: person.id, url: person.avatarURL, size: 44)
					VStack(alignment: .leading, spacing: 1) {
						Text(person.name.isEmpty ? "Alguém" : person.name).font(.system(size: 16, weight: .bold)).foregroundStyle(AppColors.text).lineLimit(1)
						if !person.handle.isEmpty { Text("@\(person.handle)").font(Type.small).foregroundStyle(AppColors.muted).lineLimit(1) }
					}
					Spacer(minLength: 0)
				}
				.contentShape(Rectangle())
			}
			.buttonStyle(.plain)
			.accessibilityLabel("Ver \(person.name)")
			trailing()
		}
		.padding(.horizontal, 16).padding(.vertical, 8)
	}
}

/// A compact pill for list rows (44 pt tall, to stay easy to tap).
struct SmallPill: View {
	let title: String
	var light = true
	let action: () -> Void

	var body: some View {
		Button(action: action) {
			Text(title).font(Type.label).foregroundStyle(light ? AppColors.pillInk : AppColors.text)
				.padding(.horizontal, 14).frame(height: 44)
				.background(light ? AppColors.pill : AppColors.field, in: Capsule())
		}
		.buttonStyle(.plain)
	}
}

private struct Tag: View {
	let text: String
	var body: some View {
		Text(text).font(Type.small).foregroundStyle(AppColors.muted)
			.padding(.horizontal, 10).padding(.vertical, 6).background(AppColors.field, in: RoundedRectangle(cornerRadius: 12))
	}
}
