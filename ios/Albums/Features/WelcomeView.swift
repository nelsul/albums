import AlbumsKit
import SwiftUI

private struct Example {
	let kind: AlbumKind, title: String, when: String, place: String, dot: Color
}

private let examples = [
	Example(kind: .trip, title: "Patagônia", when: "3–10 fev", place: "Calafate · Chaltén · Ushuaia", dot: Color(hex: 0x5AB0FF)),
	Example(kind: .wedding, title: "Ana & Léo", when: "Sáb, 14 nov", place: "Fazenda Vila Rica", dot: Color(hex: 0xFFE3B0)),
	Example(kind: .birthday, title: "30 da Bia", when: "Sáb, 2 out", place: "Casa da Bia", dot: Color(hex: 0xFFD66B)),
	Example(kind: .dayOut, title: "Domingo no parque", when: "Dom, 9 mar", place: "Ibirapuera", dot: Ink.mint),
	Example(kind: .nightOut, title: "Sexta no Baixo", when: "Sex, 21 nov", place: "Centro", dot: Color(hex: 0xFF2E93)),
]

/// First screen, as in Apple Invites: example albums turning by themselves (or by dragging) over a
/// backdrop in their colors, then email and code in a glass sheet. The same flow as Lite.
struct WelcomeView: View {
	@EnvironmentObject private var repo: Repo
	@State private var index = 0
	@State private var drag: CGFloat = 0
	@State private var signingIn = false
	@State private var email = ""
	@State private var code = ""
	@State private var askingCode = false
	@State private var busy = false
	@State private var error: String?

	private var current: Example { examples[((index % examples.count) + examples.count) % examples.count] }

	var body: some View {
		ZStack(alignment: .bottom) {
			Ink.bg.ignoresSafeArea()
			kindGradient(current.kind).opacity(0.6).blur(radius: 40).ignoresSafeArea()
				.animation(.easeInOut(duration: 0.6), value: index)
			LinearGradient(colors: [Ink.bg.opacity(0.1), Ink.bg.opacity(0.35), Ink.bg], startPoint: .top, endPoint: .bottom).ignoresSafeArea()

			VStack(spacing: 0) {
				carousel.padding(.top, 30)
				Spacer()
			}

			if signingIn {
				sheet.transition(.move(edge: .bottom).combined(with: .opacity))
			} else {
				VStack(spacing: 0) {
					Text("Boas-vindas ao").font(Type.label).foregroundStyle(Ink.muted)
					Text("Albums").font(Type.display(52)).foregroundStyle(Ink.text)
					Text("Um álbum para cada viagem, casamento, aniversário ou rolê. Todo mundo envia as fotos, em qualidade original.")
						.font(Type.text(15)).foregroundStyle(Ink.text.opacity(0.75)).multilineTextAlignment(.center).padding(.top, 8)
					Button { error = nil; signingIn = true } label: {
						Text("Entrar com e-mail").font(Type.text(17, .bold)).foregroundStyle(Ink.bg)
							.frame(width: 250, height: 56).background(Ink.text, in: Capsule())
					}
					.buttonStyle(.plain).padding(.top, 26)
					Text("Mesmo login da Cotinha e do Games Night").font(Type.small).foregroundStyle(Ink.muted).padding(.top, 8)
				}
				.padding(.horizontal, 28).padding(.bottom, 16)
				.transition(.opacity)
			}
		}
		.animation(.spring(duration: 0.35), value: signingIn)
		.task {
			// Turn by themselves while nobody is touching them.
			while !Task.isCancelled {
				try? await Task.sleep(for: .seconds(3.5))
				if drag == 0 && !signingIn { withAnimation(.spring(response: 0.6, dampingFraction: 0.85)) { index += 1 } }
			}
		}
	}

	/// Three cards at a time: the middle one stands up, the others lean away and shrink.
	private var carousel: some View {
		ZStack {
			ForEach(-1...1, id: \.self) { slot in
				let offset = CGFloat(slot) + drag / 220
				let e = examples[(((index + slot) % examples.count) + examples.count) % examples.count]
				ExampleCard(e: e)
					.frame(width: 220, height: 340)
					.scaleEffect(1 - 0.12 * min(abs(offset), 1))
					.rotationEffect(.degrees(Double(-offset * 7)))
					.offset(x: offset * 222, y: min(abs(offset), 1) * 16)
					.zIndex(slot == 0 ? 1 : 0)
					.id(index + slot)
			}
		}
		.frame(maxWidth: .infinity).frame(height: 360)
		.contentShape(Rectangle())
		.gesture(
			DragGesture()
				.onChanged { drag = $0.translation.width }
				.onEnded { v in
					let step = v.predictedEndTranslation.width < -80 ? 1 : v.predictedEndTranslation.width > 80 ? -1 : 0
					withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) { index += step; drag = 0 }
				}
		)
		.accessibilityElement(children: .ignore)
		.accessibilityLabel("Exemplos de álbuns: \(current.title)")
	}

	private var sheet: some View {
		VStack(alignment: .leading, spacing: 14) {
			HStack(alignment: .top) {
				VStack(alignment: .leading, spacing: 2) {
					Text(askingCode ? "Confira seu e-mail" : "Entrar").font(Type.display(28)).foregroundStyle(Ink.text)
					if askingCode { Text("Mandamos 6 números para \(email)").font(Type.small).foregroundStyle(Ink.muted) }
				}
				Spacer()
				Button { signingIn = false; askingCode = false; error = nil } label: {
					Image(systemName: "xmark").font(.system(size: 16, weight: .bold)).foregroundStyle(Ink.text).frame(width: 44, height: 44)
				}
				.glassEffect(.regular.interactive(), in: Circle())
				.accessibilityLabel("Fechar")
			}
			if askingCode {
				field("Código de 6 dígitos", text: $code, keyboard: .numberPad)
					.onChange(of: code) { _, new in if new.count == 6 { verify() } }
				button("Entrar", action: verify, enabled: code.count == 6)
				Button("Usar outro e-mail") { askingCode = false; code = ""; error = nil }
					.font(Type.label).foregroundStyle(Ink.muted).touchTarget()
			} else {
				field("Seu e-mail", text: $email, keyboard: .emailAddress)
				button("Receber código", action: sendCode, enabled: email.contains("@"))
			}
			if let error { Text(error).font(Type.label).foregroundStyle(Ink.error) }
		}
		.padding(22)
		.glassEffect(.regular, in: RoundedRectangle(cornerRadius: 34, style: .continuous))
		.padding(12)
	}

	private func field(_ prompt: String, text: Binding<String>, keyboard: UIKeyboardType) -> some View {
		TextField(prompt, text: text)
			.keyboardType(keyboard).textInputAutocapitalization(.never).autocorrectionDisabled()
			.textContentType(keyboard == .numberPad ? .oneTimeCode : .emailAddress)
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

/// An example album card: the kind's colors, its pill, the people, the title and when and where.
private struct ExampleCard: View {
	let e: Example

	var body: some View {
		kindGradient(e.kind)
			.overlay(LinearGradient(colors: [.clear, .black.opacity(0.55)], startPoint: .center, endPoint: .bottom))
			.overlay(alignment: .topLeading) {
				HStack(spacing: 6) { Circle().fill(e.dot).frame(width: 8, height: 8); Text(e.kind.label).font(Type.text(13, .bold)) }
					// A tint, not Liquid Glass: glass doesn't follow the card's tilt.
					.foregroundStyle(Ink.text).padding(.horizontal, 12).frame(height: 32)
					.background(.black.opacity(0.3), in: Capsule()).padding(14)
			}
			.overlay(alignment: .bottom) {
				VStack(spacing: 6) {
					HStack(spacing: -8) {
						ForEach([Ink.butter, Ink.sky, Color(hex: 0xFF9FB8), Ink.mint], id: \.self) { c in
							Circle().fill(c).frame(width: 30, height: 30).overlay(Circle().stroke(.white, lineWidth: 2))
						}
					}
					Text(e.title).font(Type.display(30)).foregroundStyle(Ink.text).multilineTextAlignment(.center).lineLimit(2).minimumScaleFactor(0.7)
					Text(e.when).font(Type.text(14, .bold)).foregroundStyle(Ink.text.opacity(0.9))
					Text(e.place).font(Type.text(13)).foregroundStyle(Ink.text.opacity(0.75)).lineLimit(1)
				}
				.padding(.horizontal, 14).padding(.bottom, 22)
			}
			.clipShape(RoundedRectangle(cornerRadius: 32, style: .continuous))
			.overlay(RoundedRectangle(cornerRadius: 32, style: .continuous).stroke(.white.opacity(0.25), lineWidth: 1))
			.shadow(color: .black.opacity(0.4), radius: 24, y: 16)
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
