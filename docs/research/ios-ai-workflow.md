# Building the albums iOS app with AI agents

> **Context (2026-11-30):** albums is native: Albums Lite (Android 11+) exists, and the iOS app comes next, in SwiftUI, for **iOS 16 and later**, on the same Go API ([api/API.md](../../api/API.md)). Almost all code is written by Claude Code in a terminal on a Mac. This note covers what that means on iOS in late 2026: the toolchain, what iOS 16 costs, how an agent builds, checks and sees its own work, and how the app reaches people's phones.

Research note, checked on 2026-11-30 on this Mac: Xcode 27.2 (27B52), Swift 6.4.2, macOS 27.2, with iOS 27.0 and 27.2 simulators installed. Claims from Apple's pages link to them. **[secondary]** marks claims found only in blogs or forums. **[checked]** marks something verified on this Mac or in Apple's own data files. **[inferred]** marks my reasoning.

## 1. TL;DR

1. **Xcode 27.2 builds for iOS 16, but can't run iOS 16.** Xcode 27 accepts deployment targets from iOS 15 to 27. Its device support starts at **iOS 17**: it doesn't install on or debug iPhones running iOS 16 ([system requirements](https://developer.apple.com/xcode/system-requirements/), [Xcode 27 release notes](https://developer.apple.com/documentation/xcode-release-notes/xcode-27-release-notes)). Apple's simulator index gives the iOS 16.4 simulator a `maxXcodeVersion` and a `maxHostVersion` of 26.99, so it doesn't run on Xcode 27 or on macOS 27 **[checked]**. Xcode 26, which still supports iOS 16 devices ([Xcode 26.6 notes](https://developer.apple.com/go/?id=xcode-26_6-sdk-rn)), needs macOS 26 and won't run on this Mac **[secondary]**.
2. **So an iOS 16 phone gets the app through TestFlight or the App Store.** That needs the paid Apple Developer Program. The free Apple ID that Viagem used (install from Xcode by cable, 7-day expiry) can't reach iOS 16 phones from Xcode 27. The TestFlight app itself needs iOS 16 ([App Store listing](https://apps.apple.com/app/testflight/id899247664)).
3. **What iOS 16 is in practice:** the iPhone 8, 8 Plus and X, which can't update past it. On TelemetryDeck's panel at the end of October 2026, iOS 27 was 36%, iOS 26 55% and iOS 18 6.6%, so iOS 16 and 17 together are a small rest ([TelemetryDeck](https://telemetrydeck.com/survey/apple/iOS/majorSystemVersions/)). The iPhone 8 is also the 4.7" phone the Lite design targets.
4. **The agent loop:**
   - **Daily driver:** `xcodebuild` from the terminal, plus Apple's **Xcode plugin for Claude Code**. The plugin gives Apple's agent skills (SwiftUI, modernization, localization and more) and Xcode's MCP server (`xcrun mcpbridge`).
   - **The UI:** the iOS Simulator tools already in this Claude app (screenshot, tap, swipe, type) on a 4.7" simulator.
   - **Optional extra:** XcodeBuildMCP.
5. **Project file: the new JSON format.** Xcode 27.2 writes `.xcproj`, a small hierarchical JSON project file, made "easier for AI coding agents to understand and modify" ([Apple](https://developer.apple.com/documentation/xcode/updating-your-xcode-project-configuration-file-format)). With buildable folders and a local Swift package for everything that isn't UI, the agent rarely touches the project at all. XcodeGen (used by Viagem) is the fallback.
6. **Stack:**
   - **Language:** Swift 6 language mode, main-actor default isolation, approachable concurrency.
   - **UI:** SwiftUI with `NavigationStack` (iOS 16), and `ObservableObject` for state (`@Observable` is iOS 17).
   - **Photos:** `PhotosPicker` (iOS 16), plus PhotoKit for originals with GPS.
   - **Uploads:** a background `URLSession` sends the same presigned 16 MiB parts as Android.
   - **Video:** AVKit.
   - **Images:** Nuke.
   - **Session:** Keychain.
   - **Glass:** Liquid Glass (`glassEffect`) on iOS 26+, and `.ultraThinMaterial` (real blur) before that, behind one modifier.
7. **Checks, cheapest first:**
   - `swift test` on the package;
   - `xcodebuild build` for iOS 16;
   - Swift Testing unit tests on a simulator;
   - swift-snapshot-testing for key screens;
   - then the app itself on a 4.7" simulator with screenshots;
   - then TestFlight on a real iOS 16 phone.

## 2. iOS 16: what it allows and what it costs

| Need | iOS 16 | Newer | Decision |
|---|---|---|---|
| Navigation | `NavigationStack`, `navigationDestination` (16) | — | use them |
| State | `ObservableObject`, `@StateObject`, `@Published` | `@Observable` (17) | `ObservableObject`. The backport, Point-Free's swift-perception, works, but needs `WithPerceptionTracking` in views on iOS 16, which agents forget ([swift-perception](https://github.com/pointfreeco/swift-perception)) |
| Picking photos | `PhotosPicker` (16) | — | picker, then the PhotoKit asset for the original with GPS (as on Android) |
| Persistence | Codable files, UserDefaults, Keychain | SwiftData (17) | none needed beyond the upload queue and session |
| Glass | `.ultraThinMaterial`, a real blur (15) | `glassEffect` (26), no backport ([forum](https://developer.apple.com/forums/thread/806630)) | one `GlassBackground` modifier with `if #available(iOS 26, *)`, kept out of view bodies **[secondary]** |
| Background uploads | background `URLSession` | — | same design as Viagem's `Uploader.swift` (parts as files, resumes after relaunch) |
| Sheets with detents | `presentationDetents` (16) | — | use them |
| Scroll position, `@Entry`, `#Preview` macro | — | 17 | `PreviewProvider`; `#Preview` needs the iOS 17 runtime anyway **[inferred]** |

The compiler enforces availability. Code that uses an iOS 17 API without `if #available` fails to build when the target is iOS 16. So `xcodebuild build` is the iOS 16 check that runs on this Mac **[inferred]**. Behaviour on iOS 16 can only be seen on a real phone through TestFlight. Apple's index puts no Xcode limit on the iOS 17.5 simulator, but Xcode 27's download service answers "not available" for 17.x and 18.x. **The oldest simulator it installs is iOS 26.4.1** (8.5 GB) **[checked]**.

## 3. Toolchain and project

- **Xcode 27.2, Swift 6.4.2** (installed). An App Store or TestFlight upload must be built with the iOS 26 SDK or later since 2026-04-28 ([Apple](https://developer.apple.com/news/upcoming-requirements/?id=04282026a)), and with Xcode 27 / the iOS 27 SDK from April 2027 **[secondary]**.
- **Deployment target:** iOS 16.0. iPhone only at first.
- **Concurrency:** Swift 6 language mode, `Default Actor Isolation = MainActor`, Approachable Concurrency on. The community recommends this for new app targets; heavier work goes off the main actor on purpose ([Swift forums](https://forums.swift.org/t/approachable-concurrency/86717)) **[secondary]**.
- **Layout:**
  - `ios/Albums.xcodeproj` in the JSON `.xcproj` format, with buildable folders.
  - `ios/AlbumsKit/`, a local Swift package: models from API.md, the API client, account login, the upload queue, dates.
  - The app target holds only SwiftUI.
  - The package builds and tests with `swift test`, with no simulator, which is the agent's fastest loop **[inferred]**.
- **Why not XcodeGen first:** Viagem's `project.yml` worked, but `.xcproj` is Apple's own answer to the same problem: JSON, readable, with an open-source Swift library ([Apple](https://developer.apple.com/documentation/xcode/updating-your-xcode-project-configuration-file-format)). Xcode 27.2 is the first release that writes it, so keep XcodeGen (installed via Homebrew) as the way back if it bites **[inferred]**.
- **Dependencies (SwiftPM, exact versions pinned):**
  - **Nuke** for images, as in Viagem;
  - **swift-snapshot-testing** (1.19.x) for tests.
  - Nothing else at the start.

## 4. The agent's tools

1. **Apple's Xcode plugin for Claude Code.**
   - **What it is:** Anthropic's marketplace entry runs `xcrun agent plugin path --plugin-format claude`, and the local Xcode writes the plugin ([Anthropic](https://www.anthropic.com/news/apple-xcode-claude-agent-sdk); what it installs: [blakecrosley.com](https://blakecrosley.com/blog/xcode-plugin-claude-code) **[secondary]**).
   - **What it brings:** Apple's agent skills, including SwiftUI best practices, "What's New in SwiftUI", app modernization and localization ([WWDC26 "What's new in Xcode 27"](https://developer.apple.com/videos/play/wwdc2026/258/)). It also brings Xcode's MCP server.
   - **Caveat:** use either the plugin or exported skills (`xcrun agent skills export`), not both **[secondary]**.
   - **Watch out:** Apple's SwiftUI skill teaches iOS 17+ APIs (`@Observable`), so AGENTS.md must say iOS 16 wins.
2. **Xcode's MCP server:** `claude mcp add --transport stdio xcode -- xcrun mcpbridge` gives Claude Code the open project's build, test, previews, diagnostics and documentation search ([Apple: giving external agents access to Xcode](https://developer.apple.com/documentation/xcode/giving-external-agents-access-to-xcode)). It needs Xcode open with the project. A headless preview, `xcrun mcp-server`, arrived in the Xcode 27 betas and is still marked as a preview **[secondary]**.
3. **The terminal, always:**
   - `xcodebuild -scheme Albums -destination 'generic/platform=iOS Simulator' build` checks that it compiles for iOS 16;
   - `xcodebuild test` runs the tests;
   - `swift test` checks the package.
   - These work without Xcode open, so they're what CI and AGENTS.md use.
4. **Seeing the app:** this Claude app's iOS Simulator tools can attach, launch, screenshot, tap and type, on an **iPhone SE (3rd generation)** simulator on iOS 26.4: 375×667 pt, the 4.7" screen **[checked]**. [XcodeBuildMCP](https://github.com/getsentry/XcodeBuildMCP) does the same from any Claude Code; it's optional here.
5. **Snapshot tests:** swift-snapshot-testing renders SwiftUI views to PNG in a test, with no app running ([README](https://github.com/pointfreeco/swift-snapshot-testing)). It's the cheap way for an agent to look at a screen at 375×667, in light and dark. Final checks stay on the simulator, because renders differ slightly **[secondary]**.

## 5. Getting it onto phones

| Way | Reaches iOS 16? | Cost | Notes |
|---|---|---|---|
| Free Apple ID, Xcode install (Viagem) | **No** from Xcode 27 (devices iOS 17+) | free | expires every 7 days; every install needs the Mac |
| Paid Developer Program + **TestFlight** | **Yes** (TestFlight app: iOS 16+) | USD 99/year | up to 10,000 testers by link; builds last 90 days; no cable |
| App Store | Yes | same account | review; later |

**Recommendation [inferred]:** the paid program and TestFlight from the first build. It's the only way an iPhone 8 or X gets the app, and it removes the 7-day reinstalls that hurt during the trip.

## 6. Design on iOS

The rules of [AGENTS.md](../../AGENTS.md) carry over: Apple Invites outside albums, and each album kind's own look inside (Trip: Cotinha in blue). On iOS:

- **Glass:** on iOS 26+ (about 90% of iPhones) the app gets real Liquid Glass, and before that a real material blur. Both look better than Lite's tint.
- **Sizes:** design and check at 375×667 pt first (iPhone 8 / SE). Touch targets ≥ 44 pt.
- **Edges:** photos run edge to edge under the bars, while controls stay inside the safe areas.
- **Shared tokens:** the colors are Android's (`AppColors`, `TripColors`, `Stickers`), copied once into a `Theme.swift`.

## 7. AGENTS.md additions for `ios/`

- iOS 16 is the floor: no `@Observable`, `#Preview`, SwiftData or `glassEffect` without `if #available`. Apple's skills may suggest them; iOS 16 wins.
- Verify with `swift test` in `ios/AlbumsKit`, `xcodebuild build` for the generic simulator, then the app on the iPhone SE (3rd generation) simulator with a screenshot.
- Never edit signing, entitlements or the team ID; those stay with Nelson.
- Never log the session token; it lives in the Keychain.

## 8. Open questions

- Whether `.xcproj` holds up with buildable folders and a local package. Try it in the first PR, with XcodeGen as the fallback.
- Which Xcode GitHub Actions' macOS images offer, for an `ios` CI job **[unverified]**.
