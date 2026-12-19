import AlbumsKit
import PhotosUI
import SwiftUI

/// My profile at the account service: photo, name, @, and signing out. "Salvar" sits in the bar, and
/// the @ is checked as it's typed (as on the new-account screen).
struct ProfileView: View {
	@EnvironmentObject private var repo: Repo
	@State private var name = ""
	@State private var handle = ""
	@State private var choosingPhoto = false
	@State private var busy = false
	@State private var error: String?
	@State private var saved = false
	@State private var signingOut = false

	private var handleProblem: String? {
		let h = Handles.clean(handle)
		guard !h.isEmpty, h != repo.account?.handle else { return nil }
		return Handles.isValid(h) ? nil : "Use de 3 a 20 letras minúsculas, números, ponto ou _."
	}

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
			Section("Nome") { TextField("Seu nome", text: $name).changed(of: name) { _ in saved = false } }
			Section {
				HStack(spacing: 2) {
					Text("@").foregroundStyle(Ink.muted)
					TextField("seu.arroba", text: $handle).textInputAutocapitalization(.never).autocorrectionDisabled()
						.changed(of: handle) { _ in saved = false }
				}
			} header: { Text("Seu @") } footer: {
				if let handleProblem { Text(handleProblem).foregroundStyle(Ink.error) } else { Text("Amigos te acham pelo @. De 3 a 20 letras, números, ponto ou _.") }
			}
			if let error { Text(error).foregroundStyle(Ink.error) }
			if saved { Label("Salvo", systemImage: "checkmark.circle.fill").foregroundStyle(Ink.mint).listRowBackground(Color.clear) }
			Section {
				NavigationLink(value: Route.storage) { Label("Armazenamento", systemImage: "internaldrive") }
				NavigationLink(value: Route.performance) { Label("Desempenho", systemImage: "speedometer") }
			}
			Section {
				Button("Sair da conta", role: .destructive) { signingOut = true }
			}
		}
		.scrollContentBackground(.hidden)
		.background(Ink.bg.ignoresSafeArea())
		.navigationTitle("Perfil")
		.toolbar(.hidden, for: .tabBar)
		.toolbar {
			ToolbarItem(placement: .confirmationAction) {
				if busy { ProgressView() } else { Button("Salvar", action: save).disabled(!changed || handleProblem != nil) }
			}
		}
		.confirmationDialog("Sair da conta?", isPresented: $signingOut, titleVisibility: .visible) {
			// The photos kept on this iPhone leave with the account.
			Button("Sair", role: .destructive) { Task { await Push.shared.forget(); await repo.signOut(); await KeptPhotos.shared.remove() } }
		} message: { Text("Para voltar, entre de novo com o seu e-mail.") }
		.onAppear {
			name = repo.account?.name ?? repo.me?.name ?? ""
			handle = repo.account?.handle ?? repo.me?.handle ?? ""
		}
		// Pinch and drag in a circle, then a 512 px JPEG.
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
			} catch { if let msg = repo.handle(error) { self.error = msg } }
		}
	}

	private func upload(_ jpeg: Data) {
		busy = true; error = nil
		Task {
			defer { busy = false }
			do { await repo.took(try await People.setAvatar(jpeg: jpeg)) } catch { if let msg = repo.handle(error) { self.error = msg } }
		}
	}
}

/// Friends, requests, and adding someone by their @. A whole row opens the person.
struct FriendsView: View {
	@EnvironmentObject private var repo: Repo
	@State private var query = ""
	@State private var found: [UserWithRelation] = []
	/// The search the results are for: "nobody" shows only once a search of at least 2 letters ended.
	@State private var searched = ""
	@State private var searching = false
	@State private var error: String?
	@State private var open: Person?
	@State private var unfriending: Person?

	private var trimmed: String { query.trimmingCharacters(in: .whitespaces) }

	var body: some View {
		List {
			if let error { Text(error).foregroundStyle(Ink.error).listRowBackground(Color.clear) }
			if !query.isEmpty {
				Section("Busca") {
					if trimmed.count < 2 {
						Text("Digite pelo menos 2 letras.").foregroundStyle(Ink.muted)
					} else if searching || searched != trimmed {
						HStack(spacing: 10) { ProgressView(); Text("Buscando…").foregroundStyle(Ink.muted) }
					} else if found.isEmpty {
						Text("Ninguém com esse nome ou @.").foregroundStyle(Ink.muted)
					}
					ForEach(found) { u in
						row(Person(id: u.id, name: u.name, handle: u.handle, avatarURL: u.avatarURL)) {
							switch Relation(rawValue: u.relation) ?? .none {
							case .friend: Text("Amigo").foregroundStyle(Ink.muted)
							case .requestSent: Text("Pedido enviado").foregroundStyle(Ink.muted)
							case .requestReceived:
								// They asked first: accept their request (not a new one of mine).
								if let r = repo.requests.incoming.first(where: { $0.user.id == u.id }) {
									Button("Aceitar") { act { try await repo.accept(r.id); query = "" } }.buttonStyle(.borderedProminent).controlSize(.large)
								} else {
									Button("Aceitar") { add(u.handle) }.buttonStyle(.borderedProminent).controlSize(.large)
								}
							case .none: Button("Adicionar") { add(u.handle) }.buttonStyle(.borderedProminent).controlSize(.large)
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
							Button("Recusar") { act { try await repo.decline(r.id) } }.buttonStyle(.bordered).controlSize(.large)
							Button("Aceitar") { act { try await repo.accept(r.id) } }.buttonStyle(.borderedProminent).controlSize(.large)
						}
					}
				}
			}
			if !repo.requests.outgoing.isEmpty {
				Section("Esperando resposta") {
					ForEach(repo.requests.outgoing) { r in
						row(r.user) { Button("Cancelar") { act { try await repo.cancel(r.id) } }.buttonStyle(.bordered).controlSize(.large) }
					}
				}
			}
			Section("Amigos") {
				if repo.friends == nil && error == nil {
					ProgressView().frame(maxWidth: .infinity).accessibilityLabel("Carregando os amigos")
				} else if repo.friends?.isEmpty == true {
					Text("Busque pelo @ para adicionar alguém.").foregroundStyle(Ink.muted)
				}
				ForEach(repo.friends ?? []) { f in
					row(f) { EmptyView() }
						.swipeActions(allowsFullSwipe: false) { Button("Desfazer amizade", role: .destructive) { unfriending = f } }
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
		// Always there: under the title it only showed after pulling the list down, and it's the one way
		// to add someone.
		.searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Nome ou @")
		.personSheet($open)
		.confirmationDialog("Desfazer a amizade com \(unfriending?.name ?? "")?", isPresented: Binding(get: { unfriending != nil }, set: { if !$0 { unfriending = nil } }), titleVisibility: .visible) {
			Button("Desfazer amizade", role: .destructive) { if let f = unfriending { act { try await repo.unfriend(f.id) } } }
		}
		.task(id: query) {
			let q = trimmed
			guard q.count >= 2 else { found = []; searched = ""; return }
			try? await Task.sleep(for: .milliseconds(300))
			guard !Task.isCancelled else { return }
			searching = true
			defer { searching = false }
			let result = (try? await People.search(q)) ?? []
			guard !Task.isCancelled else { return }
			found = result
			searched = q
		}
		.task { do { try await repo.loadPeople() } catch { if let msg = repo.handle(error) { self.error = msg } } }
		.refreshable { try? await repo.loadPeople() }
	}

	private func row<T: View>(_ p: Person, @ViewBuilder trailing: () -> T) -> some View {
		HStack(spacing: 12) {
			Button { open = p } label: {
				HStack(spacing: 12) {
					Avatar(person: p, size: 44)
					VStack(alignment: .leading, spacing: 1) {
						Text(p.name.isEmpty ? "Alguém" : p.name).font(Type.text(16, .bold)).foregroundStyle(Ink.text).lineLimit(1)
						if !p.handle.isEmpty { Text("@\(p.handle)").font(Type.small).foregroundStyle(Ink.muted).lineLimit(1) }
					}
					Spacer(minLength: 4)
				}
				.contentShape(Rectangle())
			}
			.buttonStyle(.borderless)
			.accessibilityHint("Mostra o perfil")
			HStack(spacing: 6) { trailing() }.font(Type.text(14, .semibold)).fixedSize()
		}
		.listRowBackground(Color.white.opacity(0.05))
	}

	private func add(_ handle: String) { act { _ = try await repo.befriend(handle); query = "" } }

	private func act(_ work: @escaping () async throws -> Void) {
		Task { do { try await work(); error = nil } catch { if let msg = repo.handle(error) { self.error = msg } } }
	}
}
