import AlbumsKit
import SwiftUI

/// The photo circle with a camera badge; a tap picks and frames a new one.
struct AvatarEditor: View {
	let name: String
	let id: String
	let url: String
	/// A photo picked and framed here, not sent yet (the new-account screen sends it with the rest).
	var local: UIImage?
	var busy = false
	let pick: () -> Void

	var body: some View {
		Button(action: pick) {
			ZStack(alignment: .bottomTrailing) {
				Group {
					if let local {
						Image(uiImage: local).resizable().aspectRatio(contentMode: .fill).frame(width: 104, height: 104).clipShape(Circle())
					} else {
						Avatar(name: name, id: id, url: url, size: 104)
					}
				}
				.overlay {
					if busy { Circle().fill(Color.black.opacity(0.6)).overlay(ProgressView().tint(.white)) }
				}
				.overlay(Circle().stroke(Color(argb: 0x8CFFFFFF), lineWidth: 2))
				Image(systemName: "camera.fill").font(.app(size: 15)).foregroundStyle(AppColors.pillInk)
					.frame(width: 34, height: 34).background(AppColors.pill, in: Circle())
			}
		}
		.buttonStyle(.plain)
		.disabled(busy)
		.accessibilityLabel("Trocar foto")
	}
}

/// A labeled field on the app's translucent fill.
struct ProfileField: View {
	let label: String
	@Binding var text: String
	var prefix: String?
	var caps: TextInputAutocapitalization = .words

	var body: some View {
		VStack(alignment: .leading, spacing: 4) {
			Text(label).font(Type.small).foregroundStyle(AppColors.muted)
			HStack(spacing: 0) {
				if let prefix { Text(prefix).font(Type.heading).foregroundStyle(AppColors.muted) }
				TextField("", text: $text)
					.font(Type.heading).foregroundStyle(AppColors.text)
					.textInputAutocapitalization(caps).autocorrectionDisabled(prefix != nil)
			}
			.frame(minHeight: 30)
		}
		.padding(.horizontal, 14).padding(.vertical, 8)
		.background(AppColors.field, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
	}
}

/// Asks the account service whether an @ is free, a moment after typing stops. Call `run` from
/// `.task(id: handle)`: SwiftUI cancels it when the @ changes, which is the debounce.
@MainActor
final class HandleChecker: ObservableObject {
	@Published private(set) var result: HandleCheck?

	func run(_ handle: String, current: String) async {
		guard handle != current, Handles.isValid(handle) else { return }
		try? await Task.sleep(nanoseconds: 400_000_000)
		guard !Task.isCancelled, let r = try? await People.checkHandle(handle), !Task.isCancelled else { return }
		result = r
	}

	/// The hint under the @ field, and whether the @ may be saved.
	func hint(_ handle: String, current: String) -> (text: String, color: Color, ok: Bool)? {
		if handle == current { return nil }
		if !Handles.isValid(handle) { return ("De 3 a 20 letras minúsculas, números, ponto ou _.", AppColors.muted, false) }
		guard let r = result, r.handle == handle else { return ("Conferindo…", AppColors.muted, false) }
		return r.available ? ("@\(handle) está livre", AppColors.live, true) : ("Esse @ já está em uso.", AppColors.error, false)
	}
}

/// The first screen of a brand-new account (the account service creates it with just the email): a
/// photo, a name and an @, before anything else. They're the same in every nelsul.com app.
struct NewProfileView: View {
	@EnvironmentObject private var repo: Repo
	@StateObject private var checker = HandleChecker()
	@State private var name = ""
	/// What the person typed in the @ field; nil while it just follows the name (the suggestion).
	/// Computed, never written back by the screen: two `onChange`s feeding each other lose keystrokes.
	@State private var typedHandle: String?
	@State private var photo: Data?
	@State private var picking = false
	@State private var busy = false
	@State private var error: String?

	private var handle: String {
		if let typedHandle { return typedHandle }
		if let h = repo.account?.handle, !h.isEmpty { return h }
		return Handles.suggestion(name: name, email: repo.account?.email ?? "")
	}

	var body: some View {
		let a = repo.account
		let hint = checker.hint(handle, current: a?.handle ?? "")
		let ready = !name.trimmingCharacters(in: .whitespaces).isEmpty && (hint?.ok ?? Handles.isValid(handle))
		ZStack {
			AppColors.bg.ignoresSafeArea()
			kindGradient(.trip).opacity(0.25).ignoresSafeArea()
			ScrollView {
				VStack(spacing: 14) {
					VStack(spacing: 6) {
						Text("Crie seu perfil").font(Type.title).foregroundStyle(AppColors.text)
						Text("É assim que você aparece nos álbuns. Vale também para a Cotinha e o Games Night.")
							.font(.app(size: 14)).foregroundStyle(AppColors.muted).multilineTextAlignment(.center)
					}
					.padding(.top, 28)
					AvatarEditor(name: name, id: a?.id ?? "", url: a?.avatarURL ?? "", local: photo.flatMap(UIImage.init(data:))) { hideKeyboard(); picking = true }
						.padding(.vertical, 6)
					VStack(alignment: .leading, spacing: 10) {
						ProfileField(label: "Seu nome", text: Binding(get: { name }, set: { name = String($0.prefix(40)) }))
						// Only the person's own edits come through this binding's setter.
						ProfileField(label: "Seu @", text: Binding(get: { handle }, set: { typedHandle = Handles.clean($0) }), prefix: "@", caps: .never)
						if let hint { Text(hint.text).font(Type.small).foregroundStyle(hint.color).padding(.leading, 4) }
					}
					.padding(12)
					.glass(RoundedRectangle(cornerRadius: 22, style: .continuous))
					if let error { Text(error).font(Type.label).foregroundStyle(AppColors.error).multilineTextAlignment(.center) }
					PillButton(title: "Continuar", enabled: ready, loading: busy, action: save)
					Button("Sair") { Task { await Push.shared.forget(); await repo.signOut() } }.font(Type.label).foregroundStyle(AppColors.muted).touchTarget()
				}
				.padding(.horizontal, 16)
			}
			// On a 4.7" screen the keyboard covers "Continuar": a scroll puts it away.
			.scrollDismissesKeyboard(.interactively)
		}
		.task(id: handle) { await checker.run(handle, current: a?.handle ?? "") }
		.onAppear { name = a?.name ?? "" }
		.avatarPicker(isPresented: $picking) { photo = $0 }
	}

	private func save() {
		guard !busy, let a = repo.account else { return }
		busy = true; error = nil
		Task {
			defer { busy = false }
			do {
				var now = a
				let n = name.trimmingCharacters(in: .whitespaces)
				if n != a.name { now = try await People.setName(n) }
				let h = handle
				if h != a.handle { now = try await People.setHandle(h) }
				if let photo { now = try await People.setAvatar(jpeg: photo) }
				await repo.took(now)
			} catch { self.error = repo.handle(error) }
		}
	}
}

func hideKeyboard() {
	UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
}
