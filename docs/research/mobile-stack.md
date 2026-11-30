# Mobile stack for albums

> **Decision (2026-11-29): native apps** (Kotlin/Compose on Android, Swift/SwiftUI on iOS), with a Go backend. Android comes first. The owner accepted that features get built twice, since AI agents write the code, and native is the best for on-device performance. The research below led up to this decision. It recommended Expo, which is not the choice.

Research note, checked on 2026-11-29. Versions, dates and repo stats were pulled from the sources on that day. Each claim has its source inline. Claims marked **[secondary]** come only from secondary write-ups. Claims marked **[inferred]** are my own reasoning or my reading of the curitiba-trip repo, not a vendor statement.

## 1. TL;DR

**Recommendation: React Native with Expo** (SDK 58, React Native 0.88, New Architecture only). Use dev builds and continuous native generation, build locally with Xcode and Gradle (EAS is optional), and write **local Expo Modules in Swift and Kotlin** for the parts that must be native: the background multipart uploader and reading the original photo with GPS. Use `@maplibre/maplibre-react-native` v11 for maps.

Why:
- **The most training data, and one client language.** The backend is **Go** (like cotinha and games-night), so no mobile option shares code with the backend itself. The contract comes from the Go API as an OpenAPI spec, with client types generated from it. With Expo, the phone app and the web client (if it stays SvelteKit, as in cotinha) both use the same generated TypeScript types and pure client logic like feed grouping. That replaces curitiba-trip's hand-kept `API.md`, Swift models and Kotlin models **[inferred]**. TypeScript is the most-used language on GitHub, and agent-assisted repos lean on it even more than others ([Octoverse 2026](https://github.blog/2026-10-28-octoverse-commits-pushes-reach-new-highs-in-2026-as-developers-build-with-agents/)).
- **Features get written once.** In curitiba-trip, almost every feature was written twice, at roughly the same size on iOS and Android (§2).
- **The best agent tooling from a vendor.** Expo ships a hosted MCP server whose local tools can take screenshots, tap and read logs. It also publishes `llms.txt`, an official skills repo, and an experimental `@expo/agent-cli` ([Expo MCP](https://docs.expo.dev/eas/ai/mcp/), [SDK 58](https://expo.dev/changelog/sdk-58), [expo/skills](https://github.com/expo/skills)).
- **A native escape hatch that keeps the code that already works.** `Uploader.swift` and `UploadWorker.kt` from curitiba-trip can be ported into an Expo module almost as they are ([Expo Modules](https://docs.expo.dev/modules/overview/), [local modules](https://docs.expo.dev/modules/get-started/)).

**Runner-up: Flutter** (3.50, Dart 3.14). It has the strongest headless self-check loop: the analyzer, golden-file screenshot tests and hot reload, all driven through the official Dart and Flutter MCP server. It also has the most complete background-upload plugin found (`background_downloader`). With a Go backend the gap is narrower than it would be with a TypeScript one. A Dart client can be generated from the same OpenAPI spec, so Flutter loses only the code shared with a TypeScript web client. It still comes second, because Dart has much less public code than TypeScript and Expo has more vendor agent tooling.

**Not recommended:**
- Native twins: the current pain.
- Kotlin Multiplatform with Compose: thin training data on the iOS side, maps still in Beta, and the agent tooling is desktop-only.
- Capacitor: the uploader still has to be native, and the UI is a WebView.
- PWA: no background upload on iOS.
- Skip and Lynx: credible but young, and small ecosystems.

## 2. Context: what curitiba-trip taught

Facts from `/Users/nelsul/dev/curitiba-trip`:

- **Every feature is built two or three times.** `AGENTS.md` says the apps are twins and "A feature added to one usually belongs in the other, and often on the website too". The history shows it:
  - Commits #5–#10 built iOS, then #11–#16 rebuilt the same screens for Android.
  - #19, #20 and #21 shipped one feature (Galeria/Reels) as three separate PRs for web, iOS and Android.
- **The native work is about the same size on both platforms.** Lines added per platform (from `git show --numstat`):

  | PR | Web | iOS | Android |
  |---|---|---|---|
  | #27 Reels, grid, Cotinha… | 4,147 | 2,071 | 1,906 |
  | #22 Roteiro editável | 4,634 | 1,342 | 1,247 |
  | #33 Originals, pinch zoom… | 3,054 | 1,036 | 755 |
  | #30 Notifications, Wi-Fi only | 2,314 | 301 | 307 |

  Today the repo holds ~10.4k lines of Swift and ~10.5k lines of Kotlin, for one set of screens.
- **Every API change touches three places.** You update `web/API.md`, the Swift models and the Kotlin models. Because old apps stay on phones, fields can be added but never renamed (`AGENTS.md`, "API changes").
- **Design parity needs tooling.** `design/tokens.json` generates CSS, `Theme.swift` and `Tokens.kt`. Icons are generated from `Icon.svelte`.
- **Platform pitfalls an agent hit:**
  - Android: the photo picker strips GPS, so the app needs `ACCESS_MEDIA_LOCATION` plus `setRequireOriginal`. `getCurrentLocation` can hang. `MapSnapshotter` never finishes on the emulator GPU. The emulator gets stuck on "Updating…" during reinstalls.
  - iOS: PhotoKit callbacks run off the main actor, so the helpers must be `nonisolated` to avoid crashes. The simulator ignores short taps, and notification taps and geofences can't be tested on it.
- **No automated tests.** Verification was type checks, builds and manual runs in the simulator and emulator (`AGENTS.md`). CI builds Android but not iOS.
- **Free Apple ID limits** (`ios/PLAN.md` §3): installs expire after 7 days and there is no push. Apple's capability table also shows that the free "Apple Developer" tier lacks **Associated Domains**, so it has no universal links. App Groups and Background Modes are available ([Apple: supported capabilities](https://developer.apple.com/help/account/reference/supported-capabilities-ios)). These limits apply to **every** stack in this note.
- **What worked:**
  - Background `URLSession` on iOS and WorkManager on Android, with 16 MB parts, progress saved to disk and `clientAssetId` to stop duplicates.
  - The server makes WebP display and thumbnail versions plus video posters (`web/worker/process.ts`), so clients mostly show WebP. HEIC matters only as raw upload bytes. **[inferred]** This makes HEIC handling largely independent of the stack.

## 3. Options

### 3.1 Native twins (SwiftUI + Kotlin/Compose): the current approach
- **Strengths:**
  - Full API access and the best media performance.
  - Strong compilers.
  - Good headless loops:
    - `xcodebuild` plus `simctl` (see `ios/README.md`).
    - Xcode exposes an MCP server to external agents through `xcrun mcpbridge`, but Xcode must be open with the project ([Apple](https://developer.apple.com/documentation/xcode/giving-external-agents-access-to-xcode)).
    - Android CLI 1.0 lets agents build, run "Journeys" and render Compose previews (`android studio render-compose-preview`) ([Android blog, 2026-05-19](https://developer.android.com/blog/posts/android-cli-now-stable-1-accelerate-developing-for-android-using-any-agent)).
    - An official skills repo is available ([android/skills](https://github.com/android/skills)).
- **Weaknesses:**
  - Every feature and model is written twice (§2).
  - Swift has the least public data of the main languages here (§5.1).
  - Swift strict concurrency caused a real crash in curitiba-trip **[inferred from the repo]**.
- **MapLibre:** first-class through MapLibre Native ([maplibre-native](https://github.com/maplibre/maplibre-native)).

### 3.2 React Native + Expo (recommended)
- **Status:**
  - Expo SDK 58 shipped on 2026-10-15 with React Native 0.88 ([SDK 58](https://expo.dev/changelog/sdk-58)). `expo@58.1.0` came out on 2026-11-26 ([releases](https://github.com/expo/expo/releases)).
  - React Native has run only on the New Architecture since 0.82 (2025-10-08) ([RN blog](https://reactnative.dev/blog)). RN 0.89 is at rc.3 ([releases](https://github.com/react/react-native/releases)).
- **Upload:**
  - The new `expo-file-system` `UploadTask` supports `PUT`, binary bodies and `sessionType: 'background'` on iOS.
  - But its own types say the JS task "is not restored if the app is terminated or relaunched", and the background option is iOS-only ([NetworkTasks.types.ts, 58.0.15](https://unpkg.com/expo-file-system@58.0.15/src/NetworkTasks.types.ts)).
  - The best-known RN library, `react-native-background-upload`, was last published in 2022 ([npm](https://www.npmjs.com/package/react-native-background-upload), [Vydia repo](https://github.com/Vydia/react-native-background-upload)).
  - **So write a local Expo Module** that wraps the proven Swift and Kotlin uploader from curitiba-trip (`npx create-expo-module@latest --local`) ([docs](https://docs.expo.dev/modules/get-started/)). **[inferred]**
- **Photos and GPS:**
  - `expo-media-library` reads GPS on Android through `MediaStore.setRequireOriginal` ([AssetUtils.kt](https://github.com/expo/expo/blob/main/packages/expo-media-library/android/src/main/java/expo/modules/medialibrary/assets/AssetUtils.kt)).
  - Its config plugin has `isAccessMediaLocationEnabled`, which defaults to false ([withMediaLibrary.ts](https://github.com/expo/expo/blob/main/packages/expo-media-library/plugin/src/withMediaLibrary.ts)). It supports limited access ([docs](https://docs.expo.dev/versions/latest/sdk/media-library/)).
  - The Expo docs don't say whether `expo-image-picker` keeps GPS on Android ([docs](https://docs.expo.dev/versions/latest/sdk/imagepicker/)). Plan to read originals in the native upload module, as curitiba-trip does. **[inferred]**
- **Maps:** `@maplibre/maplibre-react-native` v11.5.1 (2026-10-29) is in the MapLibre org and lists `expo >=54` and `react-native >=0.80` as peer dependencies ([npm](https://www.npmjs.com/package/@maplibre/maplibre-react-native), [repo](https://github.com/maplibre/maplibre-react-native)).
- **Notifications:**
  - The `expo-notifications` plugin sets `enableRemoteNotifications = true` by default, which adds `aps-environment` ([source](https://github.com/expo/expo/blob/main/packages/expo-notifications/plugin/src/withNotificationsIOS.ts)).
  - Set it to `false` for free signing, since push isn't available ([Apple](https://developer.apple.com/help/account/reference/supported-capabilities-ios)). **[inferred]**
- **Other building blocks:**
  - `expo-background-task` for periodic work ([docs](https://docs.expo.dev/versions/latest/sdk/background-task/)).
  - `expo-location` for background location and geofencing ([docs](https://docs.expo.dev/versions/latest/sdk/location/)).
  - `expo-video` for playback ([docs](https://docs.expo.dev/versions/latest/sdk/video/)).
  - Deep links through Expo Router ([docs](https://docs.expo.dev/linking/overview/)).
- **Local builds:** `npx expo run:ios|android --device` works without EAS ([docs](https://docs.expo.dev/guides/local-app-development/)). The docs don't cover free Apple ID signing, so verify it on day 1.
- **Churn is the main risk.** Three SDKs shipped in five months (56 on 2026-05-21, 57 on 2026-06-30, 58 on 2026-10-15) ([changelog](https://expo.dev/changelog)). SDK 58 alone:
  - made `File.write()` async;
  - changed video URIs in `expo-media-library`;
  - added a scene-delegate lifecycle;
  - removed `InteractionManager`;
  - made deep `react-native/Libraries/*` imports into type errors.

  Older APIs such as `getAssetInfoAsync` moved to `/legacy` ([SDK 58](https://expo.dev/changelog/sdk-58)). Agents trained on older code will reach for those older APIs.

### 3.3 Flutter (runner-up)
- **Status:** Flutter 3.50.0 shipped on 2026-11-11 with Dart 3.14, and 3.50.1 on 2026-11-20. Major releases come quarterly: 3.41 in Feb, 3.44 in May, 3.47 in Aug, 3.50 in Nov ([release manifest](https://storage.googleapis.com/flutter_infra_release/releases/releases_macos.json), [release notes](https://docs.flutter.dev/release/release-notes)).
- **Upload:** `background_downloader` 9.6.7 (published 2026-11-29) uses `URLSession` on iOS and WorkManager or UIDT on Android. Transfers "continue even when your app is in the background or terminated", and it supports binary uploads ([pub](https://pub.dev/packages/background_downloader), [README](https://github.com/781flyingdutchman/background_downloader)). This is the strongest ready-made option among the cross-platform stacks.
- **Photos:** `photo_manager` 3.12.0 ([pub](https://pub.dev/packages/photo_manager)).
- **Maps:** `maplibre_gl` 0.28.1 (2026-11-24, MapLibre org, Android, iOS and web) ([repo](https://github.com/maplibre/flutter-maplibre-gl)). There is also the newer `maplibre` 0.4.0 ([pub](https://pub.dev/packages/maplibre)).
- **Agent tooling:**
  - The official Dart and Flutter MCP server provides `analyze_files`, `hot_reload`, `widget_inspector`, `run_tests`, `pub_dev_search`, and `flutter_driver_command` with screenshot and tap. Its README still says "WIP… experimental" ([dart_mcp_server](https://github.com/dart-lang/ai/tree/main/pkgs/dart_mcp_server)).
  - A Claude Code plugin is available through `flutter/agent-plugins`, and `llms.txt` is published ([docs.flutter.dev/ai/mcp-server](https://docs.flutter.dev/ai/mcp-server), [llms.txt](https://docs.flutter.dev/llms.txt)).
  - Golden-file tests run headless under `flutter test` ([matchesGoldenFile](https://api.flutter.dev/flutter/flutter_test/matchesGoldenFile.html)).
- **Weaknesses:**
  - Dart can't share code with a TypeScript web client. The backend is Go, so no option shares code with it; a Dart client generated from the API's OpenAPI spec covers the contract **[inferred]**.
  - Dart has far less public code than TypeScript (§5.1).
  - Native work means Swift and Kotlin plugins anyway.

### 3.4 Kotlin Multiplatform (with and without Compose Multiplatform)
- **Status:**
  - Kotlin 2.4.21 is stable and 2.5.0 is at RC2 ([releases](https://github.com/JetBrains/kotlin/releases)).
  - Compose Multiplatform is at 1.12.2 (2026-10-15), with 1.13.0-rc01 out ([releases](https://github.com/JetBrains/compose-multiplatform/releases)).
  - Compose for iOS has been Stable since 1.8.0 (May 2025) ([JetBrains blog](https://blog.jetbrains.com/kotlin/2025/05/compose-multiplatform-1-8-0-released-compose-multiplatform-for-ios-is-stable-and-production-ready/), headline confirmed via search, not fetched).
- **Agent tooling:**
  - The Kotlin Benchmark shows Claude Code + Opus 5.5 solving 75.3% of tasks, updated 2026-11-20. It measures Kotlin only and doesn't say whether it covers KMP ([kotlinlang.org/benchmark](https://kotlinlang.org/benchmark/)).
  - The Compose Hot Reload MCP server (screenshots, semantic tree, clicks) is **experimental and Desktop-only** ([What's new 1.12](https://kotlinlang.org/docs/multiplatform/whats-new-compose-112.html)).
  - JetBrains itself warns that KMP projects "are complex enough for agents to lose track of the entire project structure" ([AI for development](https://kotlinlang.org/docs/ai-for-development.html)).
- **Maps:** `maplibre-compose` 0.20.0 is **Beta** on Android and iOS, and "minor releases can contain breaking changes" ([README](https://github.com/maplibre/maplibre-compose)).
- **Without Compose Multiplatform:** only logic is shared, and the UI is still written twice in SwiftUI and Compose. That keeps the main pain.
- **With Compose Multiplatform:** the UI is shared, but iOS-specific code such as PhotoKit and background `URLSession` is written in Kotlin against Objective-C interop, a niche with little public code (§5.1). **[inferred]**

### 3.5 Capacitor / Ionic wrapping the Svelte app
- **Status:** Capacitor 8.6.3 is current and 9.0.0-rc.1 came out on 2026-11-25 ([releases](https://github.com/ionic-team/capacitor/releases)).
- **Strength:** It reuses the Svelte UI.
- **Weaknesses:**
  - The official `@capacitor/file-transfer` docs say nothing about background or terminated-app uploads ([docs](https://capacitorjs.com/docs/apis/file-transfer)).
  - Background Runner gets "approximately up to 30 seconds" per run on iOS ([docs](https://capacitorjs.com/docs/apis/background-runner)).
  - So the uploader must be a custom native plugin, the same native work as with Expo, but with a WebView UI for reels. **[inferred]**
  - Capacitor publishes no `llms.txt` (`capacitorjs.com/llms.txt` returned 404 on 2026-11-29).
- **Maps:** MapLibre GL JS in the WebView.

### 3.6 PWA
- No Background Fetch in Safari or on iOS (MDN `browser-compat-data`: `safari: false`, [BackgroundFetchManager.json](https://github.com/mdn/browser-compat-data/blob/main/api/BackgroundFetchManager.json); [MDN](https://developer.mozilla.org/en-US/docs/Web/API/Background_Fetch_API)).
- Web Push on iOS works only for Home Screen web apps, on iOS 16.4+ ([WebKit](https://webkit.org/blog/13878/web-push-for-web-apps-on-ios-and-ipados/)).
- Big uploads would die when the app goes to the background. That's fine as the fallback (the existing website), not as the main app.

### 3.7 Other options
- **Skip** (Swift/SwiftUI to Android): 1.9.23 came out on 2026-11-25 with ~3.3k stars ([repo](https://github.com/skiptools/skip)).
  - The site says it is "free, open source, and community-funded" and outputs native SwiftUI and Compose ([skip.dev](https://skip.dev/)). It went open source in Jan 2026 **[secondary: [InfoQ](https://www.infoq.com/news/2026/01/swift-skip-open-sourced)]**.
  - No MapLibre or media modules were found. Agents would also have to know which SwiftUI subset Skip supports, and Swift is the weakest-data language here.
- **Lynx** (ReactLynx, TypeScript): 4.2.0 came out on 2026-10-27 ([repo](https://github.com/lynx-family/lynx)). It is used by TikTok and publishes `llms.txt` ([lynxjs.org](https://lynxjs.org/)).
  - The site mentions no native-module, map or video ecosystem. It's too young for this feature set.

## 4. Comparison

Scale: ++ best, + good, 0 so-so, − weak, −− blocker.

| | Native twins | **Expo / RN** | Flutter | KMP + CMP | Capacitor | PWA |
|---|---|---|---|---|---|---|
| Write once | −− | ++ | ++ | + | ++ | ++ |
| Shares code with a TS web client (backend is Go: none share with it) | −− | + | −− | −− | ++ | ++ |
| Public training data (§5.1) | 0 | ++ | + | − | + (web) | ++ |
| API stability (less churn) | + | − | + | 0 | + | ++ |
| Compiler and type feedback | ++ | + (TS strict) | ++ | ++ | + | + |
| Headless self-checks | + | + | ++ | 0 | + | ++ |
| Vendor AI tooling | + | ++ | ++ | 0 | − | n/a |
| Background multipart upload | ++ | + (own module) | + (plugin) | + (own code) | 0 (own plugin) | −− |
| Original photo + GPS | ++ | + | + | + | 0 | − |
| MapLibre | ++ | + (v11) | + (0.28) | 0 (Beta) | + (GL JS) | + |
| Reels / media performance | ++ | + **[inferred]** | + **[inferred]** | + **[inferred]** | 0 | − |
| Maturity and longevity | ++ | ++ | ++ | + | + | + |

## 5. AI-agent fit (weighted most)

### 5.1 Public training data (proxies)
Counts were pulled on 2026-11-29 from the [Stack Exchange API](https://api.stackexchange.com/docs/info) (tag question counts) and the [GitHub search API](https://docs.github.com/en/rest/search) (repo counts). These are proxies, not measures of training data.

| Stack | Stack Overflow questions | GitHub repos |
|---|---|---|
| TypeScript + React Native + Expo | 234k + 137k + 17k | 20.3M TS repos; 68.6k `react-native`, 26.7k `expo` topics |
| Dart + Flutter | 95k + 179k | 2.2M Dart repos; 91.8k `flutter` topic |
| Swift + SwiftUI | 336k + 42k | 1.8M Swift repos; 40.8k `swiftui` topic |
| Kotlin + Jetpack Compose | 98k + 14k | 2.5M Kotlin repos; 24.9k `jetpack-compose` topic |
| KMP + Compose Multiplatform | 1.9k + 0.3k | 4.9k + 2.7k topic repos |
| Capacitor / Ionic | 2.3k / 48k | 4.2k `capacitor` topic |

GitHub's Octoverse 2026 says:
- TypeScript is #1 by contributors.
- In repos created in 2026, TypeScript was the primary language in **35% of repos with an agent signal**, against 24% without.
- 44.1% of merged TypeScript PRs had detected AI involvement ([Octoverse 2026](https://github.blog/2026-10-28-octoverse-commits-pushes-reach-new-highs-in-2026-as-developers-build-with-agents/)).

For Swift, SwiftEval found "significant LLM scores drop for problems requiring language-specific features" ([arXiv 2505.24324](https://arxiv.org/abs/2505.24324v1)). No published benchmark compares TypeScript, Dart, Swift and Kotlin head to head on app tasks. Ranking agent quality by data volume is **[inferred]**.

### 5.2 API stability
- **Most stable:** Kotlin and Android Jetpack. Flutter ships quarterly with documented migrations ([breaking changes](https://docs.flutter.dev/release/breaking-changes)).
- **Least stable:** Expo and RN. RN releases every ~2 months ([RN blog](https://reactnative.dev/blog)), and Expo ships about three SDKs a year with real breaking changes (§3.2).
- **Mitigations for Expo:**
  - Pin the SDK.
  - Give the agent `docs.expo.dev/llms.txt` and the MCP `read_documentation` tool.
  - Use the `expo-upgrade` skill ([SDK 58](https://expo.dev/changelog/sdk-58)).
  - Upgrade on purpose, not by drift.

### 5.3 Compiler feedback
- Swift, Kotlin and Dart are sound, statically typed languages with fast analyzers.
- TypeScript catches less, but `strict` mode plus RN 0.87's "Strict TypeScript API" closes most gaps ([SDK 58](https://expo.dev/changelog/sdk-58)).
- In Expo, the native module code (Swift and Kotlin) still gets compiler checks from `xcodebuild` and Gradle.

### 5.4 Can the agent check its own work headlessly?
- **Expo:**
  - `tsc` and Jest run with no device.
  - `npx expo run:ios` uses the same `xcodebuild` and `simctl` loop as today.
  - The Expo MCP local tools (`automation_take_screenshot`, `automation_tap`, `automation_find_view`, `collect_app_logs`) need the `expo-mcp` dev package (0.2.4, pre-1.0) and an Expo login, and support iOS **simulators only** ([Expo MCP](https://docs.expo.dev/eas/ai/mcp/)).
  - Fast Refresh skips most rebuilds.
- **Flutter:**
  - `flutter analyze` and `flutter test` with golden files run fully headless.
  - The MCP server's hot reload, widget inspector and driver screenshots are the most complete loop found, though the server is marked experimental ([dart_mcp_server](https://github.com/dart-lang/ai/tree/main/pkgs/dart_mcp_server)).
- **Native:**
  - On iOS, `xcrun mcpbridge` needs Xcode open with the project ([Apple](https://developer.apple.com/documentation/xcode/giving-external-agents-access-to-xcode)).
  - On Android, the CLI offers Journeys and Compose preview rendering ([Android blog](https://developer.android.com/blog/posts/android-cli-now-stable-1-accelerate-developing-for-android-using-any-agent)).
  - Every check still has to run twice, once per platform.
- **KMP:** the agent tooling is Desktop-only ([What's new 1.12](https://kotlinlang.org/docs/multiplatform/whats-new-compose-112.html)).

### 5.5 How much is written twice
- **Native twins:** everything.
- **KMP without CMP:** the UI.
- **Expo and Flutter:** only the native modules (upload, original-photo reading, perhaps the check-in map snapshot). This is roughly the 1k-line `Uploader.swift` and `UploadWorker.kt` work from PR #7 and PR #14, not the ~10k lines per platform (§2). **[inferred]**

### 5.6 Vendor AI support (as of 2026-11-29)

| Vendor | MCP | llms.txt | Skills / rules | Notes |
|---|---|---|---|---|
| Expo | Hosted `mcp.expo.dev`, free plan since 2026-05-26 ([changelog](https://expo.dev/changelog/the-expo-mcp-server-is-now-available-on-the-free-plan)) | yes ([llms.txt](https://docs.expo.dev/llms.txt)) | [expo/skills](https://github.com/expo/skills) (4.3k★) | `@expo/agent-cli` (experimental). The "Expo Agent" product was wound down on 2026-07-20 ([changelog](https://expo.dev/changelog/expo-agent-ending-the-closed-beta-and-winding-the-project-down)) |
| React Native | — | yes ([llms.txt](https://reactnative.dev/llms.txt)) | — | |
| Flutter / Dart | `dart mcp-server` (experimental) | yes ([llms.txt](https://docs.flutter.dev/llms.txt)) | [flutter/agent-plugins](https://github.com/flutter/agent-plugins) | Claude Code plugin |
| JetBrains / Kotlin | IDE MCP, klibs.io MCP, Compose Hot Reload MCP (Desktop) | yes ([llms.txt](https://kotlinlang.org/llms.txt)) | [Kotlin/kotlin-agent-skills](https://github.com/Kotlin/kotlin-agent-skills) | Kotlin Benchmark |
| Apple | `xcrun mcpbridge` | — | `AGENTS.md`/`CLAUDE.md` hints | Needs Xcode open |
| Google Android | Android CLI 1.0 | none at `developer.android.com/llms.txt` (404 on 2026-11-29); the blog has its own ([index](https://developer.android.com/blog/llms.txt)) | [android/skills](https://github.com/android/skills) | Journeys, `android studio` commands |
| Capacitor | — | none at `capacitorjs.com/llms.txt` (404 on 2026-11-29) | — | |
| Lynx | — | yes ([llms.txt](https://lynxjs.org/llms.txt)) | — | |

## 6. Risks and open questions
1. **Free Apple ID + Expo local builds:** confirm on day 1 that `npx expo run:ios --device` signs with a Personal Team once `enableRemoteNotifications: false` is set. Check that no other plugin adds an entitlement the free tier lacks (Associated Domains, push).
2. **Joining by link without universal links on iOS** (no Associated Domains on the free tier): use an in-app QR scanner and a custom URL scheme. Android App Links work with side-loaded APKs **[inferred]**. Revisit when the paid program is bought.
3. **Expo upload module:** the iOS completion handler and relaunch, Android WorkManager with a foreground notification, and keeping progress in a native store, not in JS. This is the riskiest piece. Prototype it first.
4. **Android GPS:** check that the bytes uploaded from the native module keep EXIF GPS, using `setRequireOriginal` as in curitiba-trip.
5. **Reels performance in RN** (expo-video + FlashList) on a low-end Android: not measured. Prototype a 50-video feed. **[inferred risk]**
6. **Expo churn:** pin SDK 58 and upgrade once per SDK with the `expo-upgrade` skill. Keep `AGENTS.md` notes on which APIs are current (for example, the new `expo-file-system` and `expo-media-library` `Asset` APIs, not `/legacy`).
7. **Expo MCP local tools** need an Expo account and a pre-1.0 package. If they break, fall back to `simctl io booted screenshot` and `adb exec-out screencap`, as today.
8. **App size:** not measured for any option. Compare release APK and IPA sizes in the prototype (curitiba-trip's arm64 APK is ~7.5 MB, `android/README.md`).
9. **API contract with a Go backend:** decide how the Go API publishes an OpenAPI spec, either written by hand or generated from the Go handlers, and which generator produces the TypeScript (or Dart) client. CI should fail when the generated client is out of date, as curitiba-trip does with design tokens. Tools not yet evaluated **[open]**.
10. **If the Expo prototype fails on uploads or reels,** switch to Flutter. Its `background_downloader` already covers terminated-app uploads.

## 7. Sources
- curitiba-trip: `AGENTS.md`, `CONTRIBUTING.md`, `ios/README.md`, `ios/PLAN.md`, `android/README.md`, `android/PLAN.md`, `web/worker/process.ts`, `git log` (local repo)
- Expo: [changelog](https://expo.dev/changelog) · [SDK 58](https://expo.dev/changelog/sdk-58) · [MCP](https://docs.expo.dev/eas/ai/mcp/) · [MCP free plan](https://expo.dev/changelog/the-expo-mcp-server-is-now-available-on-the-free-plan) · [Expo Agent wind-down](https://expo.dev/changelog/expo-agent-ending-the-closed-beta-and-winding-the-project-down) · [llms.txt](https://docs.expo.dev/llms.txt) · [expo/skills](https://github.com/expo/skills) · [Modules overview](https://docs.expo.dev/modules/overview/) · [Local modules](https://docs.expo.dev/modules/get-started/) · [Local app development](https://docs.expo.dev/guides/local-app-development/) · [media-library](https://docs.expo.dev/versions/latest/sdk/media-library/) · [image-picker](https://docs.expo.dev/versions/latest/sdk/imagepicker/) · [background-task](https://docs.expo.dev/versions/latest/sdk/background-task/) · [location](https://docs.expo.dev/versions/latest/sdk/location/) · [video](https://docs.expo.dev/versions/latest/sdk/video/) · [linking](https://docs.expo.dev/linking/overview/) · [NetworkTasks.types.ts](https://unpkg.com/expo-file-system@58.0.15/src/NetworkTasks.types.ts) · [AssetUtils.kt](https://github.com/expo/expo/blob/main/packages/expo-media-library/android/src/main/java/expo/modules/medialibrary/assets/AssetUtils.kt) · [withMediaLibrary.ts](https://github.com/expo/expo/blob/main/packages/expo-media-library/plugin/src/withMediaLibrary.ts) · [withNotificationsIOS.ts](https://github.com/expo/expo/blob/main/packages/expo-notifications/plugin/src/withNotificationsIOS.ts) · [releases](https://github.com/expo/expo/releases)
- React Native: [blog](https://reactnative.dev/blog) · [releases](https://github.com/react/react-native/releases) · [llms.txt](https://reactnative.dev/llms.txt) · [maplibre-react-native](https://github.com/maplibre/maplibre-react-native) · [react-native-background-upload (npm)](https://www.npmjs.com/package/react-native-background-upload)
- Flutter: [release notes](https://docs.flutter.dev/release/release-notes) · [release manifest](https://storage.googleapis.com/flutter_infra_release/releases/releases_macos.json) · [breaking changes](https://docs.flutter.dev/release/breaking-changes) · [MCP docs](https://docs.flutter.dev/ai/mcp-server) · [dart_mcp_server](https://github.com/dart-lang/ai/tree/main/pkgs/dart_mcp_server) · [agent-plugins](https://github.com/flutter/agent-plugins) · [llms.txt](https://docs.flutter.dev/llms.txt) · [matchesGoldenFile](https://api.flutter.dev/flutter/flutter_test/matchesGoldenFile.html) · [background_downloader](https://github.com/781flyingdutchman/background_downloader) · [photo_manager](https://pub.dev/packages/photo_manager) · [flutter-maplibre-gl](https://github.com/maplibre/flutter-maplibre-gl) · [maplibre (pub)](https://pub.dev/packages/maplibre)
- Kotlin / JetBrains: [Kotlin releases](https://github.com/JetBrains/kotlin/releases) · [Compose MP releases](https://github.com/JetBrains/compose-multiplatform/releases) · [What's new 1.12](https://kotlinlang.org/docs/multiplatform/whats-new-compose-112.html) · [Compose iOS stable (1.8.0)](https://blog.jetbrains.com/kotlin/2025/05/compose-multiplatform-1-8-0-released-compose-multiplatform-for-ios-is-stable-and-production-ready/) · [AI for development](https://kotlinlang.org/docs/ai-for-development.html) · [Kotlin Benchmark](https://kotlinlang.org/benchmark/) · [llms.txt](https://kotlinlang.org/llms.txt) · [maplibre-compose](https://github.com/maplibre/maplibre-compose)
- Apple: [External agents in Xcode](https://developer.apple.com/documentation/xcode/giving-external-agents-access-to-xcode) · [Supported capabilities](https://developer.apple.com/help/account/reference/supported-capabilities-ios)
- Android: [Android CLI 1.0](https://developer.android.com/blog/posts/android-cli-now-stable-1-accelerate-developing-for-android-using-any-agent) · [android/skills](https://github.com/android/skills)
- Capacitor: [releases](https://github.com/ionic-team/capacitor/releases) · [file-transfer](https://capacitorjs.com/docs/apis/file-transfer) · [background-runner](https://capacitorjs.com/docs/apis/background-runner)
- Web platform: [MDN Background Fetch](https://developer.mozilla.org/en-US/docs/Web/API/Background_Fetch_API) · [browser-compat-data](https://github.com/mdn/browser-compat-data/blob/main/api/BackgroundFetchManager.json) · [WebKit Web Push](https://webkit.org/blog/13878/web-push-for-web-apps-on-ios-and-ipados/)
- Others: [Skip site](https://skip.dev/) · [Skip repo](https://github.com/skiptools/skip) · [InfoQ on Skip (secondary)](https://www.infoq.com/news/2026/01/swift-skip-open-sourced) · [Lynx site](https://lynxjs.org/) · [Lynx repo](https://github.com/lynx-family/lynx)
- Data and benchmarks: [Octoverse 2026](https://github.blog/2026-10-28-octoverse-commits-pushes-reach-new-highs-in-2026-as-developers-build-with-agents/) · [SwiftEval](https://arxiv.org/abs/2505.24324v1) · [Stack Exchange API](https://api.stackexchange.com/docs/info) · [GitHub search API](https://docs.github.com/en/rest/search)
