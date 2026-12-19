import AlbumsKit
import SwiftUI

private struct Example {
	let kind: AlbumKind, title: String, when: String, place: String, dot: Color, photo: String
}

private let examples = [
	Example(kind: .trip, title: "Curitiba", when: "11–18 nov", place: "MON · Jardim Botânico", dot: Color(hex: 0x5AB0FF), photo: "welcome-trip"),
	Example(kind: .wedding, title: "Marcos & Larissa", when: "Sáb, 14 nov", place: "Curitiba", dot: Color(hex: 0xFFE3B0), photo: "welcome-wedding"),
	Example(kind: .dayOut, title: "Domingo no parque", when: "Dom, 16 nov", place: "Curitiba", dot: Ink.mint, photo: "welcome-dayout"),
	Example(kind: .nightOut, title: "Sexta no Baixo", when: "Sex, 13 nov", place: "Largo da Ordem", dot: Color(hex: 0xFF2E93), photo: "welcome-nightout"),
]

/// The welcome photos live only on Nelson's Mac (Resources/Welcome is git-ignored: the repo is public
/// and they show real people). Without them a card shows its kind's colors.
private enum WelcomePhotos {
	static let cache: [String: UIImage] = {
		var out: [String: UIImage] = [:]
		for e in examples {
			if let url = Bundle.main.url(forResource: e.photo, withExtension: "jpg"), let img = UIImage(contentsOfFile: url.path) { out[e.photo] = img }
		}
		return out
	}()
}

/// First screen, as in Apple Invites: example albums turning by themselves (or by dragging) over a
/// backdrop in their colors, then email and code in a glass sheet.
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
	@FocusState private var emailFocused: Bool
	@Environment(\.accessibilityReduceMotion) private var reduceMotion

	private var current: Example { examples[((index % examples.count) + examples.count) % examples.count] }

	var body: some View {
		ZStack(alignment: .bottom) {
			Ink.bg.ignoresSafeArea()
			// The middle card's photo, blurred behind everything (its colors where there's no photo).
			kindGradient(current.kind).opacity(0.6)
				// (On a phone kept light, only the colors: no big live blur.)
				.overlay { if Tuning.shared.effects, let img = WelcomePhotos.cache[current.photo] { Image(uiImage: img).resizable().scaledToFill().opacity(0.7) } }
				.blur(radius: Tuning.shared.effects ? 50 : 0, opaque: true)
				.ignoresSafeArea()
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
						Text("Entrar com e-mail").font(Type.text(17, .bold)).foregroundStyle(Ink.bg).multilineTextAlignment(.center)
							.padding(.horizontal, 24).frame(minWidth: 250, maxWidth: 340, minHeight: 56).background(Ink.text, in: Capsule())
					}
					.buttonStyle(.plain).padding(.top, 26)
					Text("Já usa a Cotinha ou o Games Night? É o mesmo login.").font(Type.small).foregroundStyle(Ink.muted).multilineTextAlignment(.center).padding(.top, 8)
				}
				.padding(.horizontal, 28).padding(.bottom, 16)
				.transition(.opacity)
			}
		}
		.animation(.spring(duration: 0.35), value: signingIn)
		.task {
			// Turn by themselves while nobody is touching them (not with Reduce Motion: a swipe turns them).
			guard !reduceMotion else { return }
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
				.glass(interactive: true, in: Circle())
				.accessibilityLabel("Fechar")
			}
			if askingCode {
				CodeBoxes(code: $code, wrong: error != nil && code.isEmpty)
					.changed(of: code) { new in if new.count == 6 { verify() } }
					.overlay { if busy { ProgressView().tint(Ink.text).padding(10).glass(in: Circle()) } }
				// Six digits sign in by themselves: no button to tap.
				HStack {
					Button("Usar outro e-mail") { askingCode = false; code = ""; error = nil }
					Spacer()
					Button("Reenviar código") { code = ""; sendCode() }.disabled(busy)
				}
				.font(Type.label).foregroundStyle(Ink.muted).frame(minHeight: 44)
			} else {
				field("Seu e-mail", text: $email, keyboard: .emailAddress)
					.focused($emailFocused)
					.onAppear { emailFocused = true }
					.onSubmit(sendCode)
				button("Receber código", action: sendCode, enabled: email.contains("@"))
			}
			if let error { Text(error).font(Type.label).foregroundStyle(Ink.error) }
		}
		.padding(22)
		.glass(in: RoundedRectangle(cornerRadius: 34, style: .continuous))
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

/// An example album card: a photo from a real album, the kind's pill, and the title, when and where
/// over a dark fade, like an invitation.
private struct ExampleCard: View {
	let e: Example

	var body: some View {
		kindGradient(e.kind)
			.overlay {
				if let img = WelcomePhotos.cache[e.photo] {
					Image(uiImage: img).resizable().scaledToFill().allowsHitTesting(false)
				}
			}
			.overlay(LinearGradient(stops: [.init(color: .black.opacity(0.25), location: 0), .init(color: .clear, location: 0.25),
				.init(color: .clear, location: 0.45), .init(color: .black.opacity(0.85), location: 1)], startPoint: .top, endPoint: .bottom))
			.overlay(alignment: .topLeading) {
				HStack(spacing: 6) { Circle().fill(e.dot).frame(width: 8, height: 8); Text(e.kind.label).font(Type.text(13, .bold)) }
					// A tint, not Liquid Glass: glass doesn't follow the card's tilt.
					.foregroundStyle(.white).padding(.horizontal, 12).frame(height: 32)
					.background(.black.opacity(0.35), in: Capsule())
					.overlay(Capsule().stroke(.white.opacity(0.25), lineWidth: 1))
					.padding(14)
			}
			.overlay(alignment: .bottomLeading) {
				VStack(alignment: .leading, spacing: 4) {
					Text(e.title).font(Type.display(30)).foregroundStyle(.white).lineLimit(2).minimumScaleFactor(0.7)
						.shadow(color: .black.opacity(0.4), radius: 8, y: 2)
					Text(e.when).font(Type.text(14, .bold)).foregroundStyle(.white.opacity(0.95))
					Text(e.place).font(Type.text(13, .medium)).foregroundStyle(.white.opacity(0.75)).lineLimit(1)
				}
				.padding(.horizontal, 18).padding(.bottom, 20)
			}
			.clipShape(RoundedRectangle(cornerRadius: 34, style: .continuous))
			.overlay(RoundedRectangle(cornerRadius: 34, style: .continuous).stroke(.white.opacity(0.3), lineWidth: 1))
			.shadow(color: .black.opacity(0.5), radius: 30, y: 20)
	}
}

/// Six boxes for the email code. A hidden field takes the typing (and iOS's "From Mail" suggestion);
/// the boxes show the digits, the next one lit, and shake when the code is wrong.
private struct CodeBoxes: View {
	@Binding var code: String
	var wrong: Bool
	@FocusState private var focused: Bool
	@State private var shake: CGFloat = 0

	var body: some View {
		ZStack {
			TextField("", text: $code)
				.keyboardType(.numberPad).textContentType(.oneTimeCode)
				.focused($focused)
				.foregroundStyle(.clear).tint(.clear)
				.accessibilityLabel("Código de 6 dígitos")
				.changed(of: code) { new in
					let digits = String(new.filter(\.isNumber).prefix(6))
					if digits != new { code = digits }
				}
			HStack(spacing: 8) {
				ForEach(0..<6, id: \.self) { i in
					let chars = Array(code)
					let on = focused && i == min(chars.count, 5)
					Text(i < chars.count ? String(chars[i]) : "")
						.font(Type.display(30)).monospacedDigit().foregroundStyle(Ink.text)
						.frame(maxWidth: .infinity).frame(height: 62)
						.background(.white.opacity(i < chars.count ? 0.16 : 0.08), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
						.overlay(RoundedRectangle(cornerRadius: 16, style: .continuous)
							.stroke(wrong ? Ink.error : on ? Ink.text : .white.opacity(0.15), lineWidth: on || wrong ? 2 : 1))
						.overlay(alignment: .bottom) {
							if on && i >= chars.count { Capsule().fill(Ink.text).frame(width: 18, height: 3).padding(.bottom, 12).opacity(0.9) }
						}
						.scaleEffect(i < chars.count ? 1 : 0.97)
						.animation(.spring(duration: 0.25), value: chars.count)
				}
			}
			.modifier(Shake(amount: shake))
			.allowsHitTesting(false)
		}
		.contentShape(Rectangle())
		.onTapGesture { focused = true }
		.onAppear { focused = true }
		.changed(of: wrong) { w in if w { withAnimation(.linear(duration: 0.4)) { shake += 1 } } }
	}
}

private struct Shake: GeometryEffect {
	var amount: CGFloat
	var animatableData: CGFloat {
		get { amount }
		set { amount = newValue }
	}
	func effectValue(size: CGSize) -> ProjectionTransform {
		ProjectionTransform(CGAffineTransform(translationX: 10 * sin(amount * .pi * 6), y: 0))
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
				.changed(of: name) { n in if handle.isEmpty || handle == Handles.suggestion(name: String(n.dropLast()), email: repo.account?.email ?? "") { handle = Handles.suggestion(name: n, email: repo.account?.email ?? "") } }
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
