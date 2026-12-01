import AlbumsKit
import PhotosUI
import SwiftUI

/// My profile at the account service: photo, name, @, and signing out.
struct ProfileView: View {
	@EnvironmentObject private var repo: Repo
	@State private var name = ""
	@State private var handle = ""
	@State private var choosingPhoto = false
	@State private var busy = false
	@State private var error: String?
	@State private var saved = false

	var body: some View {
		Form {
			Section {
				HStack {
					Spacer()
					Button { choosingPhoto = true } label: {
						ZStack(alignment: .bottomTrailing) {
							if let me = repo.me { Avatar(person: Person(id: me.id, name: name.isEmpty ? me.name : name, handle: me.handle, avatarURL: repo.account?.avatarURL ?? me.avatarURL), size: 110) }
							Image(systemName: "camera.fill").font(.system(size: 14, weight: .bold)).foregroundStyle(Ink.bg)
								.frame(width: 34, height: 34).background(Ink.text, in: Circle())
						}
					}
					.buttonStyle(.plain)
					.accessibilityLabel("Trocar foto")
					Spacer()
				}
				.listRowBackground(Color.clear)
			}
			Section("Nome") { TextField("Seu nome", text: $name) }
			Section {
				HStack(spacing: 2) {
					Text("@").foregroundStyle(Ink.muted)
					TextField("seu.arroba", text: $handle).textInputAutocapitalization(.never).autocorrectionDisabled()
				}
			} header: { Text("Seu @") } footer: { Text("Amigos te acham pelo @. De 3 a 20 letras, números, ponto ou _.") }
			if let error { Text(error).foregroundStyle(Ink.error) }
			Section {
				Button("Salvar", action: save).disabled(busy || !changed)
				if saved { Text("Salvo.").foregroundStyle(Ink.mint) }
			}
			Section {
				Button("Sair da conta", role: .destructive) { Task { await Push.shared.forget(); await repo.signOut() } }
			}
		}
		.scrollContentBackground(.hidden)
		.background(Ink.bg.ignoresSafeArea())
		.navigationTitle("Perfil")
		.toolbar(.hidden, for: .tabBar)
		.onAppear {
			name = repo.account?.name ?? repo.me?.name ?? ""
			handle = repo.account?.handle ?? repo.me?.handle ?? ""
		}
		// Pinch and drag in a circle, then a 512 px JPEG (the same framer as Lite).
		.avatarPicker(isPresented: $choosingPhoto) { jpeg in upload(jpeg) }
	}

	private var changed: Bool {
		name.trimmingCharacters(in: .whitespaces) != (repo.account?.name ?? "") || Handles.clean(handle) != (repo.account?.handle ?? "")
	}

	private func save() {
		busy = true; error = nil; saved = false
		Task {
			defer { busy = false }
			do {
				var a = repo.account
				let n = name.trimmingCharacters(in: .whitespaces)
				if n != a?.name { a = try await People.setName(n) }
				let h = Handles.clean(handle)
				if h != a?.handle {
					guard Handles.isValid(h) else { error = "Esse @ não vale: use de 3 a 20 letras minúsculas, números, ponto ou _."; return }
					a = try await People.setHandle(h)
				}
				if let a { await repo.took(a) }
				saved = true
			} catch { self.error = repo.handle(error) }
		}
	}

	private func upload(_ jpeg: Data) {
		busy = true; error = nil
		Task {
			defer { busy = false }
			do { await repo.took(try await People.setAvatar(jpeg: jpeg)) } catch { self.error = repo.handle(error) }
		}
	}
}

/// Friends, requests, and adding someone by their @.
struct FriendsView: View {
	@EnvironmentObject private var repo: Repo
	@State private var query = ""
	@State private var found: [UserWithRelation] = []
	@State private var error: String?
	@State private var open: Person?

	var body: some View {
		List {
			if let error { Text(error).foregroundStyle(Ink.error).listRowBackground(Color.clear) }
			if !query.isEmpty {
				Section("Busca") {
					if found.isEmpty { Text("Ninguém com esse nome ou @.").foregroundStyle(Ink.muted) }
					ForEach(found) { u in
						row(Person(id: u.id, name: u.name, handle: u.handle, avatarURL: u.avatarURL)) {
							switch Relation(rawValue: u.relation) ?? .none {
							case .friend: Text("Amigo").foregroundStyle(Ink.muted)
							case .requestSent: Text("Pedido enviado").foregroundStyle(Ink.muted)
							case .requestReceived, .none: Button("Adicionar") { add(u.handle) }.buttonStyle(.borderedProminent)
							case .me: EmptyView()
							}
						}
					}
				}
			}
			if !repo.requests.incoming.isEmpty {
				Section("Pedidos de amizade") {
					ForEach(repo.requests.incoming) { r in
						row(r.user) {
							Button("Recusar") { act { try await repo.decline(r.id) } }.buttonStyle(.bordered)
							Button("Aceitar") { act { try await repo.accept(r.id) } }.buttonStyle(.borderedProminent)
						}
					}
				}
			}
			if !repo.requests.outgoing.isEmpty {
				Section("Esperando resposta") {
					ForEach(repo.requests.outgoing) { r in
						row(r.user) { Button("Cancelar") { act { try await repo.cancel(r.id) } }.buttonStyle(.bordered) }
					}
				}
			}
			Section("Amigos") {
				if repo.friends?.isEmpty == true { Text("Busque pelo @ para adicionar alguém.").foregroundStyle(Ink.muted) }
				ForEach(repo.friends ?? []) { f in
					row(f) { EmptyView() }
						.swipeActions { Button("Desfazer amizade", role: .destructive) { act { try await repo.unfriend(f.id) } } }
				}
			}
			if let handle = repo.account?.handle, !handle.isEmpty {
				Section {
					ShareLink(item: "Me adiciona no Albums: @\(handle)") { Label("Compartilhar meu @\(handle)", systemImage: "square.and.arrow.up") }
				}
			}
		}
		.scrollContentBackground(.hidden)
		.background(Ink.bg.ignoresSafeArea())
		.navigationTitle("Amigos")
		.searchable(text: $query, prompt: "Nome ou @")
		.personSheet($open)
		.task(id: query) {
			let q = query.trimmingCharacters(in: .whitespaces)
			guard q.count >= 2 else { found = []; return }
			try? await Task.sleep(for: .milliseconds(300))
			found = (try? await People.search(q)) ?? []
		}
		.task { do { try await repo.loadPeople() } catch { self.error = repo.handle(error) } }
		.refreshable { try? await repo.loadPeople() }
	}

	private func row<T: View>(_ p: Person, @ViewBuilder trailing: () -> T) -> some View {
		HStack(spacing: 12) {
			Button { open = p } label: { Avatar(person: p, size: 44) }.buttonStyle(.borderless).accessibilityLabel("Ver \(p.name)")
			VStack(alignment: .leading, spacing: 1) {
				Text(p.name.isEmpty ? "Alguém" : p.name).font(Type.text(16, .bold)).lineLimit(1)
				if !p.handle.isEmpty { Text("@\(p.handle)").font(Type.small).foregroundStyle(Ink.muted) }
			}
			Spacer(minLength: 4)
			HStack(spacing: 6) { trailing() }.font(Type.text(14, .semibold)).fixedSize()
		}
		.listRowBackground(Color.white.opacity(0.05))
	}

	private func add(_ handle: String) { act { _ = try await repo.befriend(handle); query = "" } }

	private func act(_ work: @escaping () async throws -> Void) {
		Task { do { try await work(); error = nil } catch { self.error = repo.handle(error) } }
	}
}
