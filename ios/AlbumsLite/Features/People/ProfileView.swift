import AlbumsKit
import SwiftUI

/// My profile: photo, name and @. They belong to the account service, so they're the same in every
/// nelsul.com app. Also the way to friends and to signing out.
struct ProfileView: View {
	@EnvironmentObject private var repo: Repo
	@Environment(\.dismiss) private var dismiss
	@StateObject private var checker = HandleChecker()
	@State private var name = ""
	@State private var handle = ""
	@State private var picking = false
	@State private var photoBusy = false
	@State private var saving = false
	@State private var saved = false
	@State private var error: String?

	var body: some View {
		let a = repo.account
		let nameChanged = a != nil && name.trimmingCharacters(in: .whitespaces) != a!.name
		let handleChanged = a != nil && handle != a!.handle
		let hint = checker.hint(handle, current: a?.handle ?? "")
		let ok = !name.trimmingCharacters(in: .whitespaces).isEmpty && (!handleChanged || hint?.ok == true)

		VStack(spacing: 0) {
			HStack {
				GlassIconButton(systemName: "chevron.left", label: "Voltar") { dismiss() }.frame(width: 88, alignment: .leading)
				Spacer()
				Text("Perfil").font(Type.heading).foregroundStyle(AppColors.text)
				Spacer()
				// Saving lives up here, where the keyboard never covers it.
				ZStack(alignment: .trailing) {
					// Holds the slot open when there's nothing to save, so the title stays centered.
					Color.clear.frame(width: 88, height: 44)
					if nameChanged || handleChanged {
						Button(saving ? "Salvando…" : "Salvar", action: save)
							.font(Type.label).foregroundStyle(ok ? AppColors.pillInk : AppColors.text)
							.padding(.horizontal, 14).frame(height: 44)
							.background(ok ? AppColors.pill : AppColors.field, in: Capsule())
							.disabled(!ok || saving)
					}
				}
				.frame(width: 88, alignment: .trailing)
			}
			.padding(.horizontal, 16).padding(.vertical, 6)

			ScrollView {
				VStack(spacing: 12) {
					AvatarEditor(name: a?.name ?? "", id: a?.id ?? "", url: a?.avatarURL ?? "", busy: photoBusy) { picking = true }
						.padding(.top, 8)
					if let a, !a.avatarURL.isEmpty, !photoBusy {
						Button("Remover foto", action: removePhoto).font(Type.label).foregroundStyle(AppColors.muted).touchTarget()
					}
					VStack(alignment: .leading, spacing: 10) {
						ProfileField(label: "Nome", text: $name)
						ProfileField(label: "Seu @", text: $handle, prefix: "@", caps: .never)
						if let hint { Text(hint.text).font(Type.small).foregroundStyle(hint.color).padding(.leading, 4) }
					}
					.padding(12)
					.glass(RoundedRectangle(cornerRadius: 22, style: .continuous))
					if let error { Text(error).font(Type.label).foregroundStyle(AppColors.error).multilineTextAlignment(.center) }
					if saved && !nameChanged && !handleChanged { Text("Salvo.").font(Type.label).foregroundStyle(AppColors.live) }

					Button { repo.path.append(.friends) } label: {
						HStack(spacing: 12) {
							Image(systemName: "person.2").font(.app(size: 19, weight: .semibold)).foregroundStyle(AppColors.text)
							VStack(alignment: .leading, spacing: 1) {
								Text("Amigos").font(Type.heading).foregroundStyle(AppColors.text)
								Text(repo.friends.map { "\($0.count) \($0.count == 1 ? "amigo" : "amigos")" } ?? "Pedidos e amizades").font(Type.small).foregroundStyle(AppColors.muted)
							}
							Spacer()
							if !repo.requests.incoming.isEmpty {
								Text("\(repo.requests.incoming.count)").font(.app(size: 12, weight: .bold)).foregroundStyle(AppColors.pillInk)
									.frame(width: 24, height: 24).background(AppColors.error, in: Circle())
							}
							Image(systemName: "chevron.right").font(.app(size: 14, weight: .semibold)).foregroundStyle(AppColors.muted)
						}
						.padding(14)
						.glass(RoundedRectangle(cornerRadius: 22, style: .continuous))
						// The whole row is the button, not only its text.
						.contentShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
					}
					.buttonStyle(.plain)

					Text("Seu perfil e seus amigos são os mesmos no Cotinha e no Games Night.")
						.font(.app(size: 12)).foregroundStyle(AppColors.faint).multilineTextAlignment(.center)
					GhostButton(title: "Sair", color: AppColors.error) { Task { await Push.shared.forget(); await repo.signOut() } }
				}
				.padding(.horizontal, 16).padding(.bottom, 16)
			}
		}
		.background(AppColors.bg.ignoresSafeArea())
		.onAppear { name = a?.name ?? ""; handle = a?.handle ?? "" }
		.task {
			await repo.loadAccount()
			if let a = repo.account, !nameChanged, !handleChanged { name = a.name; handle = a.handle }
			try? await repo.loadPeople()
		}
		.onChange(of: name) { v in if v.count > 40 { name = String(v.prefix(40)) }; saved = false }
		.onChange(of: handle) { v in
			let clean = Handles.clean(v)
			if clean != v { handle = clean; return }
			saved = false
		}
		.task(id: handle) { await checker.run(handle, current: repo.account?.handle ?? "") }
		.avatarPicker(isPresented: $picking) { jpeg in
			photoBusy = true; error = nil
			Task {
				defer { photoBusy = false }
				do { await repo.took(try await People.setAvatar(jpeg: jpeg)) } catch { self.error = repo.handle(error) }
			}
		}
	}

	private func save() {
		guard let a = repo.account, !saving else { return }
		saving = true; error = nil; saved = false
		UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
		Task {
			defer { saving = false }
			do {
				var now = a
				let n = name.trimmingCharacters(in: .whitespaces)
				if n != a.name { now = try await People.setName(n) }
				if handle != a.handle { now = try await People.setHandle(handle) }
				await repo.took(now)
				name = now.name; handle = now.handle
				saved = true
			} catch { self.error = repo.handle(error) }
		}
	}

	private func removePhoto() {
		photoBusy = true; error = nil
		Task {
			defer { photoBusy = false }
			do { await repo.took(try await People.removeAvatar()) } catch { self.error = repo.handle(error) }
		}
	}
}
