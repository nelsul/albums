import AlbumsKit
import PhotosUI
import SwiftUI

/// My profile at the account service: photo, name, @, and signing out.
struct ProfileView: View {
	@EnvironmentObject private var repo: Repo
	@State private var name = ""
	@State private var handle = ""
	@State private var photo: PhotosPickerItem?
	@State private var busy = false
	@State private var error: String?
	@State private var saved = false

	var body: some View {
		Form {
			Section {
				HStack {
					Spacer()
					// Worked out here, on the main actor: the picker's label closure isn't.
					let person = repo.me.map { me in Person(id: me.id, name: name.isEmpty ? me.name : name, handle: me.handle, avatarURL: repo.account?.avatarURL ?? me.avatarURL) }
					let ink = Ink.bg, fill = Ink.text
					PhotosPicker(selection: $photo, matching: .images) {
						ZStack(alignment: .bottomTrailing) {
							if let person { Avatar(person: person, size: 110) }
							Image(systemName: "camera.fill").font(.system(size: 14, weight: .bold)).foregroundStyle(ink)
								.frame(width: 34, height: 34).background(fill, in: Circle())
						}
					}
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
				Button("Sair da conta", role: .destructive) { Task { await repo.signOut() } }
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
		.onChange(of: photo) { _, item in if let item { upload(item) } }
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

	/// The photo, cut to a centered square and sent at 512 px.
	private func upload(_ item: PhotosPickerItem) {
		busy = true; error = nil
		Task {
			defer { busy = false; photo = nil }
			do {
				guard let data = try await item.loadTransferable(type: Data.self), let jpeg = Self.square(data, side: 512) else { error = "Não deu para ler essa foto."; return }
				await repo.took(try await People.setAvatar(jpeg: jpeg))
			} catch { self.error = repo.handle(error) }
		}
	}

	nonisolated static func square(_ data: Data, side: CGFloat) -> Data? {
		guard let src = CGImageSourceCreateWithData(data as CFData, nil),
			  let img = CGImageSourceCreateThumbnailAtIndex(src, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceThumbnailMaxPixelSize: 1600] as CFDictionary)
		else { return nil }
		let s = min(img.width, img.height)
		guard let cropped = img.cropping(to: CGRect(x: (img.width - s) / 2, y: (img.height - s) / 2, width: s, height: s)) else { return nil }
		let r = UIGraphicsImageRenderer(size: CGSize(width: side, height: side), format: { let f = UIGraphicsImageRendererFormat(); f.scale = 1; return f }())
		return r.jpegData(withCompressionQuality: 0.85) { _ in UIImage(cgImage: cropped).draw(in: CGRect(x: 0, y: 0, width: side, height: side)) }
	}
}

/// Friends, requests, and adding someone by their @.
struct FriendsView: View {
	@EnvironmentObject private var repo: Repo
	@State private var query = ""
	@State private var found: [UserWithRelation] = []
	@State private var error: String?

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
			Avatar(person: p, size: 44)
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
