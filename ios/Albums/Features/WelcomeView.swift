import AlbumsKit
import SwiftUI

/// Sign in with the email code from the account service, over a soft backdrop. Same flow as Lite.
struct WelcomeView: View {
	@EnvironmentObject private var repo: Repo
	@State private var email = ""
	@State private var code = ""
	@State private var askingCode = false
	@State private var busy = false
	@State private var error: String?
	@FocusState private var focused: Bool

	var body: some View {
		ZStack(alignment: .bottom) {
			kindGradient(.trip).opacity(0.9).ignoresSafeArea()
			LinearGradient(colors: [.clear, Ink.bg], startPoint: .center, endPoint: .bottom).ignoresSafeArea()

			VStack(alignment: .leading, spacing: 14) {
				Text("Albums").font(Type.display(52)).foregroundStyle(Ink.text)
				Text("Fotos e vídeos das viagens, casamentos e festas, com quem estava lá.")
					.font(Type.text(17, .medium)).foregroundStyle(Ink.text.opacity(0.85))
				Spacer().frame(height: 8)
				if askingCode {
					Text("Mandamos um código para \(email).").font(Type.small).foregroundStyle(Ink.muted)
					field("Código de 6 dígitos", text: $code, keyboard: .numberPad)
						.onChange(of: code) { _, new in if new.count == 6 { verify() } }
					button("Entrar", action: verify, enabled: code.count == 6)
					Button("Usar outro email") { askingCode = false; code = ""; error = nil }
						.font(Type.label).foregroundStyle(Ink.text).touchTarget()
				} else {
					field("Seu email", text: $email, keyboard: .emailAddress)
					button("Receber código", action: sendCode, enabled: email.contains("@"))
				}
				if let error { Text(error).font(Type.label).foregroundStyle(Ink.error) }
			}
			.padding(22)
			.glassEffect(.regular, in: RoundedRectangle(cornerRadius: 34, style: .continuous))
			.padding(12)
		}
	}

	private func field(_ prompt: String, text: Binding<String>, keyboard: UIKeyboardType) -> some View {
		TextField(prompt, text: text)
			.keyboardType(keyboard).textInputAutocapitalization(.never).autocorrectionDisabled()
			.textContentType(keyboard == .numberPad ? .oneTimeCode : .emailAddress)
			.focused($focused)
			.font(Type.text(17, .medium)).foregroundStyle(Ink.text)
			.padding(.horizontal, 16).frame(height: 54)
			.background(Color.white.opacity(0.1), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
	}

	private func button(_ title: String, action: @escaping () -> Void, enabled: Bool) -> some View {
		Button(action: action) {
			ZStack {
				if busy { ProgressView().tint(Ink.bg) } else { Text(title).font(Type.text(17, .bold)) }
			}
			.frame(maxWidth: .infinity, minHeight: 54)
			.foregroundStyle(Ink.bg)
			.background(Ink.text.opacity(enabled ? 1 : 0.45), in: Capsule())
		}
		.buttonStyle(.plain)
		.disabled(!enabled || busy)
	}

	private func sendCode() {
		guard !busy, email.contains("@") else { return }
		busy = true; error = nil
		Task {
			defer { busy = false }
			do { try await Accounts.requestCode(email); code = ""; askingCode = true } catch { self.error = (error as? APIError)?.message ?? "Algo deu errado." }
		}
	}

	private func verify() {
		guard !busy, code.count == 6 else { return }
		busy = true; error = nil
		Task {
			defer { busy = false }
			do { try await Accounts.verify(email, code); await repo.signedInNow() } catch { self.error = (error as? APIError)?.message ?? "Algo deu errado."; code = "" }
		}
	}
}

/// A new account has only its email: a name and an @ before anything else. (The photo comes later,
/// from the profile.)
struct NewProfileView: View {
	@EnvironmentObject private var repo: Repo
	@State private var name = ""
	@State private var handle = ""
	@State private var busy = false
	@State private var error: String?

	var body: some View {
		VStack(alignment: .leading, spacing: 14) {
			Text("Como te chamam?").font(Type.display(34)).foregroundStyle(Ink.text)
			TextField("Seu nome", text: $name)
				.font(Type.text(17, .medium)).padding(.horizontal, 16).frame(height: 54)
				.background(Color.white.opacity(0.1), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
				.onChange(of: name) { _, n in if handle.isEmpty || handle == Handles.suggestion(name: String(n.dropLast()), email: repo.account?.email ?? "") { handle = Handles.suggestion(name: n, email: repo.account?.email ?? "") } }
			HStack(spacing: 2) {
				Text("@").foregroundStyle(Ink.muted)
				TextField("seu.arroba", text: $handle).textInputAutocapitalization(.never).autocorrectionDisabled()
			}
			.font(Type.text(17, .medium)).padding(.horizontal, 16).frame(height: 54)
			.background(Color.white.opacity(0.1), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
			if let error { Text(error).font(Type.label).foregroundStyle(Ink.error) }
			Spacer()
			Button(action: save) {
				Text("Continuar").font(Type.text(17, .bold)).foregroundStyle(Ink.bg)
					.frame(maxWidth: .infinity, minHeight: 54).background(Ink.text, in: Capsule())
			}
			.buttonStyle(.plain)
			.disabled(busy || name.trimmingCharacters(in: .whitespaces).isEmpty || !Handles.isValid(Handles.clean(handle)))
		}
		.padding(20)
		.background(Ink.bg.ignoresSafeArea())
	}

	private func save() {
		busy = true; error = nil
		Task {
			defer { busy = false }
			do {
				_ = try await People.setName(name.trimmingCharacters(in: .whitespaces))
				await repo.took(try await People.setHandle(Handles.clean(handle)))
			} catch { self.error = repo.handle(error) }
		}
	}
}
