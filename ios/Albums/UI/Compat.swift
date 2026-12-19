import SwiftUI

/// The app runs from iOS 16 (an iPhone 8) to the newest system. What only newer systems have is asked
/// for here, once, with what older ones show instead: Liquid Glass (iOS 26), the photo growing out of
/// its tile (iOS 18), bouncing symbols (iOS 17). Screens call these, never `if #available` themselves.
enum Compat {
	/// The debug launch argument `-legacy YES` takes the paths of iOS 16 on a newer simulator (the
	/// classic glass, the UIKit photo pager), to look at them without an old system.
	static let legacy: Bool = {
		#if DEBUG
		UserDefaults.standard.bool(forKey: "legacy")
		#else
		false
		#endif
	}()
}

/// Liquid Glass where the system has it. Before iOS 26, a material blur with a hairline; with the
/// visual effects turned off (Perfil › Desempenho), a plain dark tint: no live blur behind a scroll.
private struct Glass<S: Shape>: ViewModifier {
	let shape: S
	var interactive = false
	/// Nothing drawn (a picked chip has its own fill), but the same place in the hierarchy.
	var off = false

	func body(content: Content) -> some View {
		if #available(iOS 26, *), !Compat.legacy {
			content.glassEffect(off ? .identity : interactive ? .regular.interactive() : .regular, in: shape)
		} else if off {
			content
		} else if Tuning.shared.effects {
			content
				.background(Color.black.opacity(0.18), in: shape)
				.background(.ultraThinMaterial, in: shape)
				.overlay(shape.stroke(Color.white.opacity(0.14), lineWidth: 1))
		} else {
			content
				.background(Color(hex: 0x24252D).opacity(0.94), in: shape)
				.overlay(shape.stroke(Color.white.opacity(0.14), lineWidth: 1))
		}
	}
}

/// Glass shapes close together that merge and split (iOS 26); before it, just what's inside.
struct GlassGroup<Content: View>: View {
	var spacing: CGFloat
	@ViewBuilder var content: () -> Content

	var body: some View {
		if #available(iOS 26, *), !Compat.legacy {
			GlassEffectContainer(spacing: spacing) { content() }
		} else {
			content()
		}
	}
}

extension View {
	func glass<S: Shape>(interactive: Bool = false, off: Bool = false, in shape: S) -> some View {
		modifier(Glass(shape: shape, interactive: interactive, off: off))
	}

	/// Runs when a value changes, with the new one (and first, as the view appears, with `initial`).
	/// iOS 16's `onChange`, which every system still has.
	@ViewBuilder func changed<V: Equatable>(of value: V, initial: Bool = false, _ action: @escaping (V) -> Void) -> some View {
		if initial {
			onChange(of: value, perform: action).onAppear { action(value) }
		} else {
			onChange(of: value, perform: action)
		}
	}

	/// Where a screen grows out of when it opens (iOS 18), with `zoomed(from:in:)` on that screen.
	@ViewBuilder func zoomSource(_ id: some Hashable, in space: Namespace.ID) -> some View {
		if #available(iOS 18, *) { matchedTransitionSource(id: id, in: space) } else { self }
	}

	/// Opens growing out of its `zoomSource` (iOS 18); before it, the usual push.
	@ViewBuilder func zoomed(from id: some Hashable, in space: Namespace.ID) -> some View {
		if #available(iOS 18, *) { navigationTransition(.zoom(sourceID: id, in: space)) } else { self }
	}

	/// A symbol that bounces when a value changes (iOS 17).
	@ViewBuilder func bounce(on value: some Equatable) -> some View {
		if #available(iOS 17, *) { symbolEffect(.bounce, value: value) } else { self }
	}

	/// Pushes a screen while an item is set, and clears it on the way back (`navigationDestination(item:)`
	/// is iOS 17).
	func destination<Item: Hashable, Destination: View>(item: Binding<Item?>, @ViewBuilder _ destination: @escaping (Item) -> Destination) -> some View {
		modifier(ItemDestination(item: item, destination: destination))
	}

	/// A round system button (iOS 17); before it, a capsule.
	@ViewBuilder func roundBorder() -> some View {
		if #available(iOS 17, *) { buttonBorderShape(.circle) } else { buttonBorderShape(.capsule) }
	}

	/// The tab bar that shrinks while scrolling down (iOS 26).
	@ViewBuilder func shrinkingTabBar() -> some View {
		if #available(iOS 26, *) { tabBarMinimizeBehavior(.onScrollDown) } else { self }
	}

	/// HDR photos keep their brightness (iOS 17) once the server sends them (albums-full.md §3).
	@ViewBuilder func highDynamicRange() -> some View {
		if #available(iOS 17, *) { allowedDynamicRange(.high) } else { self }
	}
}

private struct ItemDestination<Item: Hashable, Destination: View>: ViewModifier {
	@Binding var item: Item?
	@ViewBuilder let destination: (Item) -> Destination
	/// The item on screen: still drawn while the screen slides away, after the binding was cleared.
	@State private var shown: Item?

	func body(content: Content) -> some View {
		content
			.navigationDestination(isPresented: Binding(get: { item != nil }, set: { if !$0 { item = nil } })) {
				if let value = item ?? shown { destination(value) }
			}
			.onChange(of: item) { now in if let now { shown = now } }
	}
}

/// "Nothing here", as `ContentUnavailableView` (iOS 17) says it.
struct NothingHere: View {
	let title: String
	let systemImage: String

	var body: some View {
		VStack(spacing: 12) {
			Image(systemName: systemImage).font(.system(size: 44, weight: .semibold)).foregroundStyle(Ink.muted)
			Text(title).font(Type.text(20, .bold)).foregroundStyle(Ink.text).multilineTextAlignment(.center)
		}
		.padding(32)
		.frame(maxWidth: .infinity, maxHeight: .infinity)
		.accessibilityElement(children: .combine)
	}
}
