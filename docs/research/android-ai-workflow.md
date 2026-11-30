# Building the albums Android app with AI agents

> **Context (2026-11-29):** albums is native: Kotlin and Jetpack Compose on Android first, SwiftUI later, with a Go backend (see [mobile-stack.md](mobile-stack.md)). Almost all code is written by AI agents, mainly Claude Code in a terminal on a Mac. The owner side-loads signed APKs. This note covers how to set that up so an agent can build, check and see its own work without a human.

Research note, checked on 2026-11-29. Versions come from Google Maven, Maven Central, the Gradle Plugin Portal and GitHub releases, all pulled that day. Each claim has its source inline. Claims marked **[secondary]** come only from secondary write-ups. Claims marked **[inferred]** are my own reasoning or my reading of the curitiba-trip repo, not a vendor statement. Claims marked **[unverified]** could not be checked against a primary source before the fetch budget ran out.

## 1. TL;DR

1. **Install Google's Android CLI and its Claude Code plugin.** Android CLI is Google's official terminal tool for agents. It went 1.0 at I/O on 2026-05-19, and the current build is 1.1.16919734 (November 2026) ([1.0 post](https://developer.android.com/blog/posts/android-cli-now-stable-1-accelerate-developing-for-android-using-any-agent), [release notes](https://developer.android.com/tools/agents/android-cli/release-notes)). It builds, installs, runs, starts headless emulators, dumps the UI tree as JSON, taps by selector, takes screenshots, and **renders Compose `@Preview`s to PNG with no device and no IDE** (`android preview render`). Install it with `brew tap android/tap && brew install android-cli`, then `claude plugin marketplace add android/android-cli-plugin` and `claude plugin install android-cli@android-cli-plugin` ([download](https://developer.android.com/tools/agents/android-cli/download), [agent plugins](https://developer.android.com/tools/agents/android-cli/agent-plugins)).
2. **Add the official Android skills only where they help:** `navigation-3`, `testing-setup`, `agp-9-upgrade`, `camerax`, `edge-to-edge`, `jetpack-compose-performance`, `r8-analyzer`, and `play-policy-insights` later. Use `android skills add <name> --project=.` ([android/skills](https://github.com/android/skills), 10.8k★; [catalog](https://developer.android.com/tools/agents/android-skills/browse)).
3. **No IDE in the loop.** Everything below runs from Gradle and the Android CLI. Android Studio Rabbit 2 (stable since 2026-10-28) can host Claude as a "Bring Your Own Agent" over ACP, and `android studio …` commands need Studio open. Both are optional extras, not part of the loop ([Rabbit 2 post](https://developer.android.com/blog/posts/ai-agents-android-studio-integration)).
4. **Toolchain:** AGP **9.5.3**, Gradle **9.9.3**, Kotlin **2.4.21** (built-in Kotlin, so no `kotlin-android` plugin), KSP **2.3.14**, Compose BOM **2026.11.01** (Compose 1.13, Material 3 1.5), compileSdk/targetSdk **37**, minSdk **26**, JDK 17 or newer. This is the same set Home Assistant's Android app ships today (§4.10).
5. **Architecture:** single activity, UDF with `ViewModel` + `StateFlow` + `collectAsStateWithLifecycle`, repositories, **Navigation 3** (Google now names it in its "strongly recommended" list), **Hilt** with KSP, Room 3, DataStore, WorkManager, Retrofit 3 + OkHttp 5 + kotlinx.serialization, Coil 3, Media3, the photo picker plus the MediaStore original for GPS, CameraX, and MapLibre Android 13.8.0 ([architecture recommendations](https://developer.android.com/topic/architecture/recommendations)).
6. **The self-check loop, cheapest first:**
   - `./gradlew :app:assembleDebug` with the configuration cache on;
   - `ktlintCheck` and `lint`;
   - JVM unit tests;
   - Robolectric Compose UI tests;
   - **Roborazzi** screenshot tests, which run on the JVM and write a PNG plus a deterministic `*.uitree.json` that an agent can grep;
   - `android preview render` for quick looks;
   - only then a headless emulator, driven with `android run`, `android layout`, `android input` and `android screen capture`.
7. **Screenshot tests: Roborazzi first.** Roborazzi, Compose Preview Screenshot Testing (CPST) and Paparazzi all run without an emulator. Roborazzi (1.79.0) is the most mature and is what Now in Android uses. CPST is official but still an experimental, alpha engine (0.0.1-alpha17), and its standalone plugin is already deprecated in favour of AGP test suites. Paparazzi is only at 2.0.0 alphas ([CPST](https://developer.android.com/studio/preview/compose-screenshot-testing), [Roborazzi](https://github.com/takahirom/roborazzi), [Paparazzi](https://github.com/cashapp/paparazzi)).
8. **API client from the Go spec:**
   - Generate it with openapi-generator **7.28.0**: `kotlin` generator, `library=jvm-retrofit2`, `serializationLibrary=kotlinx_serialization`, `useCoroutines=true`.
   - Output goes to `build/` and is never hand-edited.
   - CI fails if the committed `openapi.yaml` no longer matches what the Go code emits.
   - Fabrikt (29.2.0) is the fallback.
9. **Guidance file:** one `AGENTS.md` (Claude Code reads it natively since v2.1.277 when no `CLAUDE.md` exists), under 200 lines. It holds exact verify commands, "stable versions only" and the curitiba-trip pitfalls. Longer procedures go into project skills ([Claude Code memory](https://code.claude.com/docs/en/memory)). Now in Android, Thunderbird, Element X, Home Assistant, DuckDuckGo and Wikipedia all ship one.
10. **CI:** GitHub Actions with these jobs:
    - `checkout@v7`, `setup-java@v6` and `gradle/actions/setup-gradle@v6`;
    - lint and ktlint;
    - unit and Robolectric tests;
    - `verifyRoborazziDebug`, uploading the diff images when it fails;
    - `assembleDebug`;
    - a tag-triggered job that rebuilds the keystore from a base64 secret, then signs and `apksigner verify`s the release APK.

    Screenshot baselines are recorded **in CI** (Linux), not on the Mac, which is Now in Android's rule.

## 2. Context: what curitiba-trip taught

From `curitiba-trip/android/README.md`, `android/PLAN.md`, `AGENTS.md` ("Known pitfalls") and `android/app/build.gradle.kts`:

- **The setup that worked:** a single `:app` module with Compose, OkHttp + kotlinx.serialization (one `Api` object), Coil 3, WorkManager uploads in 16 MB parts, MapLibre Android, fused location, and an Android Keystore token store. It used a version catalog: AGP 9.5.1, Kotlin 2.4.20, Compose BOM 2026.08.00, Navigation Compose 2.10.2, minSdk 26 and target/compile 37. Release builds are arm64-only with R8, and signing reads a git-ignored `keystore.properties`.
- **Verification was manual:** type checks, builds and emulator runs. There were no automated tests, and CI built the app without testing it (`AGENTS.md`). This note mainly fixes that gap. **[inferred]**
- **Pitfalls that belong in the new `AGENTS.md`:**
  - **"Updating…" hang:** reinstalling over a running app can leave the emulator stuck on "Updating…". Force-stop the app first, and reboot the emulator if it hangs.
  - **MapLibre's `MapSnapshotter`** never finishes on the emulator GPU. Snapshot the on-screen map instead (`MapLibreMap.snapshot`).
  - **The system photo picker strips GPS.** To keep it, read the MediaStore original with `ACCESS_MEDIA_LOCATION` and `MediaStore.setRequireOriginal`.
  - **`getCurrentLocation` can hang**, so give it a timeout and a last-known fallback.
  - **Local server:** use `adb reverse tcp:<port> tcp:<port>`. `10.0.2.2` didn't connect in this setup.
  - **Test media:** `adb push` files to `/sdcard/Pictures`, then broadcast a media scan. Set the position with `adb emu geo fix <lng> <lat>` and grant permissions with `adb shell pm grant`.
  - **Taps get lost** while a slow emulator boots. Wait for the screen first.
  - **Caches:** key R2 media caches by the object path, not by the signed URL.
  - **Signing:** every update must be signed with the same release key.

## 3. Google's own AI tooling for Android

### 3.1 Android CLI (the piece that matters for a terminal agent)
- **What it is:** a single `android` binary that "standardizes core development competencies for agent-first workflows". It also targets CI ([overview](https://developer.android.com/tools/agents/android-cli)).
  - **1.0:** shipped at I/O (2026-05-19) with Journeys and the `android studio` bridge ([post](https://developer.android.com/blog/posts/android-cli-now-stable-1-accelerate-developing-for-android-using-any-agent)).
  - **Since then:** remote physical devices through Android Device Streaming (Oct 2026) ([post](https://developer.android.com/blog/posts/android-cli-device-streaming-and-skills)), and `preview`, `profiler`, `analyze`, `signals` and Device Hub at Android Dev Summit (2026-10-28) ([ADS post](https://developer.android.com/blog/posts/android-dev-summit-26-developer-tools-performance)).
- **Install on a Mac:** `brew tap android/tap && brew install android-cli`, or the `curl … install.sh | bash` user-local installer ([download](https://developer.android.com/tools/agents/android-cli/download)). Then:
  - run `android init` to install the `android-cli` skill for detected agents;
  - keep it current with `android update` ([overview](https://developer.android.com/tools/agents/android-cli)).
- **Commands that work headless, with no IDE** ([command reference](https://developer.android.com/tools/agents/android-cli/commands)):

  | Need | Command | Notes |
  |---|---|---|
  | SDK setup | `android sdk install/list/update` | Takes an inter-process lock, so parallel agents don't clash (Sept 2026 notes) |
  | Build | `android build` | Wraps Gradle. Gradle itself stays the source of truth **[inferred]** |
  | Install / run | `android install`, `android run :app` | Delta installs, "orders of magnitude faster than adb". `:app` defaults to the `debug` variant ([notes](https://developer.android.com/tools/agents/android-cli/release-notes)) |
  | Artifact paths | `android describe` | Writes JSON with build targets and APK locations |
  | Emulators | `android emulator create/start/stop/list`, `start --headless` | Non-zero exit codes on failure since Nov 2026. The old `emulator` tool is now documented as deprecated in favour of this ([emulator CLI](https://developer.android.com/studio/run/emulator-commandline)) |
  | **See the UI as data** | `android layout [--full] [--flat] [--no-idle] -o file.json` | Live UI hierarchy as JSON: text, resource IDs, content descriptions, bounds ([layout](https://developer.android.com/tools/agents/android-cli/commands/layout)) |
  | Interact | `android input tap/text/swipe/scroll/key` | Selectors such as `text=Submit` or `id=email,class=EditText`. Prints JSON results since Nov 2026 |
  | **See the UI as pixels** | `android screen capture [--annotate] -o ui.png`, `android screen resolve --screenshot=ui.png --string="input tap #N"` | Numbered boxes on detected elements, then coordinates from a box number ([screen](https://developer.android.com/tools/agents/android-cli/commands/screen)) |
  | **Render previews without a device** | `android preview list`, `android preview render :app --fqn=… [--component-tree] [--daemon] -o out/` | PNG plus a component-tree JSON (bounds, source locations, semantics, modifiers). "Runs without a device or an IDE" ([preview render](https://developer.android.com/tools/agents/android-cli/commands/preview_render)) |
  | Docs | `android docs search/fetch` | Searches the Android Knowledge Base |
  | Performance | `android profiler systemtrace`, `heapdump capture`, `android analyze <apk>` | `analyze` reports R8 metrics as JSON |
  | Field data | `android signals …` | Firebase Crashlytics only. Not relevant until albums ships Crashlytics |
  | Real devices | `android device remote create/connect` | Needs `android auth login` and a Google Cloud project |

- **Google's own figure:** "agents that used `android preview` completed UI tasks 77% faster while using up to 3x fewer tokens" in Google's internal testing ([ADS post](https://developer.android.com/blog/posts/android-dev-summit-26-developer-tools-performance)). This is a vendor number, not an independent one.
- **Journeys:** natural-language descriptions of user flows, saved in the project. *Your* agent executes them "based on what it sees on the device" through the CLI, and they can run in CI ([Journeys](https://developer.android.com/tools/agents/android-cli/journeys)). They cost agent tokens on every run and aren't deterministic. Use them for smoke checks, not as regression gates. **[inferred]**
- **Needs Android Studio running:** `android studio check / analyze-file / find-declaration / find-usages / render-compose-preview / version-lookup / open-file`. These connect to a running Studio that has the project open ([1.0 post](https://developer.android.com/blog/posts/android-cli-now-stable-1-accelerate-developing-for-android-using-any-agent)). They aren't part of the headless loop. `version-lookup` would be handy against "latest" traps (§9), but it needs the IDE.
- **Telemetry:** the CLI records which commands and flags you use, not their values. Opt out with `--no-metrics`, or put the flag in `~/.androidrc` ([overview](https://developer.android.com/tools/agents/android-cli)).

### 3.2 Skills, knowledge and `llms.txt`
- **The skills repo:** [android/skills](https://github.com/android/skills) has 10.8k★, Apache-2.0, and its last push was 2026-11-23. It doesn't take public contributions. Google says every skill "is backed by evaluations", that there are "over 30 skills across more than 20 areas", and that skills target fast-moving areas where models "often fall short" ([ADS post](https://developer.android.com/blog/posts/android-dev-summit-26-developer-tools-performance)).
- **Installing skills:** either `android skills add <skill> --project=…`, or a Claude Code marketplace with `/plugin marketplace add android/skills` and then `/plugin install android-skills@android-skills` ([repo README](https://github.com/android/skills)).
- **Relevant to albums:** `navigation-3`, `testing-setup` (unit, Compose UI and screenshot strategy), `agp-9-upgrade`, `camerax`, `edge-to-edge`, `adaptive`, `jetpack-compose-performance`, `anr-audit-and-fix`, `android-intent-security`, `android-permissions-security`, `r8-analyzer` and `play-policy-insights` ([catalog](https://developer.android.com/tools/agents/android-skills/browse)).
- **JetBrains' Kotlin skills:** [Kotlin/kotlin-agent-skills](https://github.com/Kotlin/kotlin-agent-skills) (1.1k★) adds `kotlin-tooling-agp9-migration` and others.
- **`llms.txt`:** `developer.android.com/llms.txt` is **404** (checked 2026-11-29). Sections do have their own files, though:
  - [blog/llms.txt](https://developer.android.com/blog/llms.txt), [tools/agents/android-cli/llms.txt](https://developer.android.com/tools/agents/android-cli/llms.txt), [topic/architecture/llms.txt](https://developer.android.com/topic/architecture/llms.txt) and [jetpack/androidx/llms.txt](https://developer.android.com/jetpack/androidx/llms.txt);
  - each page also has a Markdown twin at `<page>.md.txt`, as these indexes show.

  So an agent can read raw docs cheaply, or call `android docs search`.

### 3.3 Inside the IDE (optional for albums)
- **Gemini in Android Studio / Agent Mode** is still built in, but Google now recommends the Antigravity agent for Gemini ([BYOA post, 2026-09-24](https://developer.android.com/blog/posts/build-your-way-use-any-ai-agent-of-your-choice-in-android-studio)).
- **Bring Your Own Agent** is stable in **Android Studio Rabbit 2** (2026-10-28):
  - more than 40 Agent Client Protocol (ACP) agents, including "Claude Agent", with access to the emulator, build, Logcat and Compose previews;
  - a skills manager and AI "Change Review" ([Rabbit 2 post](https://developer.android.com/blog/posts/ai-agents-android-studio-integration)).

  It's useful for reviewing an agent's diff visually, but it's an IDE session, not headless.
- **Studio as an MCP client:** Studio can *consume* remote MCP servers, not stdio ones ([Add an MCP server](https://developer.android.com/studio/gemini/add-mcp-server)). No primary source shows Studio *exposing* an MCP server to external agents. The `android studio` CLI bridge fills that role.
- **Lightbuild** is a declarative YAML build in early preview. Google itself says to keep using Gradle and AGP for production apps ([ADS post](https://developer.android.com/blog/posts/android-dev-summit-26-developer-tools-performance)). Skip it.
- **Android Bench 2.0** ranks models and agent harnesses on multi-day Android tasks ([ADS post](https://developer.android.com/blog/posts/android-dev-summit-26-developer-tools-performance), [bench](https://developer.android.com/bench)). Check it when picking a model.

## 4. Claude Code specifics

### 4.1 What Anthropic documents
- **No Android page.** Anthropic's docs have no Android development page. "Claude Code on mobile" is about steering sessions from the phone app ([docs index](https://code.claude.com/docs/llms.txt), [mobile](https://code.claude.com/docs/en/mobile.md)).
- **The only device integration is iOS.** Claude Code Desktop has an **iOS** Simulator pane, in public beta. From the CLI, Claude reaches the iOS Simulator through computer use ([iOS simulator](https://code.claude.com/docs/en/desktop-ios-simulator)). There is no Android emulator pane. A third-party write-up claims one is built and gated **[secondary, unconfirmed]** ([runtimewire](https://runtimewire.com/article/claude-desktop-is-ready-to-test-android-apps-whenever-anthropic-flips-the-switch)). For Android, the official route is Google's CLI plugin.
- **Code intelligence:** Anthropic's official marketplace has `kotlin-lsp`. Install it with `/plugin install kotlin-lsp@claude-plugins-official` after `brew install JetBrains/utils/kotlin-lsp`. It gives Claude diagnostics after each edit and an `LSP` tool for go-to-definition ([code intelligence](https://code.claude.com/docs/en/plugins/code-intelligence)). The server is **Alpha**, and its README lists AGP support as "experimental" ([Kotlin/kotlin-lsp](https://github.com/Kotlin/kotlin-lsp), 3.6k★, v271.3588.0 on 2026-11-28). Try it. If it misreports or eats memory, the Gradle compile is the real check. **[inferred]**
- **Instruction files:**
  - Claude Code reads `AGENTS.md` natively (v2.1.277+) when there is no `CLAUDE.md`. A `CLAUDE.md` that is just `@AGENTS.md` also works (Element X does this).
  - Target under 200 lines.
  - Put file-type-specific rules in `.claude/rules/` with `paths:` ([memory](https://code.claude.com/docs/en/memory)).

### 4.2 Plugins, skills and MCP servers for Android

| Tool | What it adds | Maturity (2026-11-29) | Verdict |
|---|---|---|---|
| [android/android-cli-plugin](https://github.com/android/android-cli-plugin) | Only the `android-cli` skill (no MCP server). It teaches Claude the CLI | Official Google. 7★, but a bot workflow updates the skill (last commit 2026-11-15) | **Use** |
| [android/skills](https://github.com/android/skills) | ~30+ evaluated skills | Official, 10.8k★, active | **Use selectively** |
| `kotlin-lsp@claude-plugins-official` | LSP diagnostics and navigation | Plugin official; server Alpha | Try |
| [Roborazzi skill](https://github.com/takahirom/roborazzi) (`npx skills add takahirom/roborazzi`) | Roborazzi docs as a skill | Maintainer-shipped | Use with Roborazzi |
| [mobile-next/mobile-mcp](https://github.com/mobile-next/mobile-mcp) | MCP server: devices, apps, tap/swipe, screenshots, logs, crash reports. Reads the accessibility tree first. Android **and** iOS simulators | 11.0k★, Apache-2.0, v1.0.20 (2026-11-24), company-backed (Mobile Next) | Backup. Worth it later for iOS parity |
| [minhalvp/android-mcp-server](https://github.com/minhalvp/android-mcp-server) | adb wrapper MCP | 815★, single maintainer | Skip |
| [Maestro](https://github.com/mobile-dev-inc/Maestro) | YAML end-to-end flows on emulators, used by Home Assistant | 16.6k★, CLI 2.13.0 (2026-11-27) | Later, for scripted end-to-end tests |

- **Prefer CLI + skill over MCP for the main loop.** Bash commands cost no standing context, and Google maintains them. The Android CLI already returns JSON for layout and input. **[inferred]**
- **Hooks:** a `PostToolUse` hook on `Edit|Write` of `*.kt` files can run `ktlint --format` on the edited file. Keep hooks fast and leave the full checks to the agent's verify step ([hooks guide](https://code.claude.com/docs/en/hooks-guide.md)). **[inferred]**

## 5. The headless self-check loop

### 5.1 What each step needs and whether the agent can *see* UI

| Step | Command | Needs emulator? | Needs IDE? | Agent sees UI? |
|---|---|---|---|---|
| Compile | `./gradlew :app:assembleDebug` | no | no | — |
| Format/style | `./gradlew ktlintCheck` (`ktlintFormat` to fix) | no | no | — |
| Android Lint | `./gradlew :app:lintDebug` | no | no | — |
| detekt (optional) | `./gradlew detekt` | no | no | — |
| Unit tests | `./gradlew testDebugUnitTest` | no | no | — |
| Compose UI tests on JVM | Robolectric + `createComposeRule()` in `src/test` | no | no | via semantics asserts |
| Screenshot tests | `./gradlew verifyRoborazziDebug` | no | no | **yes**: PNG, `_compare.png` diff, `*.uitree.json` |
| Preview render | `android preview render :app --fqn=… --component-tree` | no | no | **yes**: PNG + component JSON |
| Run on emulator | `android emulator start --headless`, `android run :app` | yes (headless OK) | no | — |
| Live UI tree | `android layout --pretty` or `adb exec-out uiautomator dump /dev/tty` | yes | no | **yes**: JSON/XML |
| Live screenshot | `android screen capture -o s.png` or `adb exec-out screencap -p > s.png` | yes | no | **yes**: PNG |
| Instrumented tests | `./gradlew pixel6api35DebugAndroidTest` (GMD) | GMD boots its own | no | via test asserts |
| Journeys | via the `android-cli` skill | yes | no | yes (agent vision) |

### 5.2 Builds
- **AGP 9.5.3 compatibility:** AGP 9.5 needs Gradle ≥ 9.6.0, JDK 17 and Build Tools 36.0.0, and supports up to API 37 ([AGP 9.5 notes](https://developer.android.com/build/releases/gradle-plugin)). Gradle 9.9.3 shipped on 2026-11-27 ([releases](https://github.com/gradle/gradle/releases)). detekt's table lists Gradle 9.9.3 + Kotlin 2.4.21 + AGP 9.5.3 as a tested combo ([detekt compatibility](https://detekt.dev/docs/introduction/compatibility/)).
- **Built-in Kotlin (AGP 9):**
  - Don't apply `org.jetbrains.kotlin.android`.
  - `kapt` is incompatible, so use KSP.
  - `kotlinOptions{}` becomes `kotlin { compilerOptions{} }`.
  - On AGP 9.0–9.5 the default KGP is 2.2.10. Declaring `org.jetbrains.kotlin.plugin.compose` at 2.4.21 aligns KGP to 2.4.21 ([built-in Kotlin](https://developer.android.com/build/migrate-to-built-in-kotlin)).
- **The configuration cache is not on by default.** Set `org.gradle.configuration-cache=true`, plus `org.gradle.caching=true` and `org.gradle.parallel=true`. Keep `problems=fail` ([Gradle docs](https://docs.gradle.org/current/userguide/configuration_cache_enabling.html)). Home Assistant's Android repo runs all of these, plus `configuration-cache.parallel` ([gradle.properties](https://github.com/home-assistant/android/blob/main/gradle.properties)).
- **Agent rules for builds:** build the narrowest task (`:app:assembleDebug`, not `build`), never `clean` as a reflex, and keep the daemon warm. **[inferred]**

### 5.3 Lint and static analysis
- **Android Lint** is built into AGP: `lintDebug`, with a `lint-baseline.xml` if needed ([lint](https://developer.android.com/studio/write/lint)).
- **ktlint:** use `org.jlleitschuh.gradle.ktlint` **14.2.0**, which runs ktlint 1.8.0, with `.editorconfig` rules ([ktlint-gradle](https://github.com/JLLeitschuh/ktlint-gradle), [ktlint releases](https://github.com/pinterest/ktlint/releases)). Spotless 8.12.0 is the alternative that Now in Android uses.
- **detekt:** no stable detekt supports Kotlin 2.3+/AGP 9. The last stable, 1.23.8, tops out at Kotlin 2.0.21 and AGP 8.8.1. 2.0.0-alpha.7 (plugin id `dev.detekt`) supports Kotlin 2.4.21 and AGP 9.5.3 ([compatibility](https://detekt.dev/docs/introduction/compatibility/)). Home Assistant runs 2.0.0-alpha.6. For albums, start with Lint + ktlint and add detekt 2.0 plus [compose-rules](https://mrmans0n.github.io/compose-rules/) 0.6.8 when it goes stable, or accept the alpha. **[inferred]**

### 5.4 Unit tests
- **Scope:** JUnit 4 + `kotlinx-coroutines-test` 1.11.0 + Turbine 1.2.1 + Truth 1.4.5. Test ViewModels (assert `StateFlow.value`), repositories and pure logic such as feed grouping and upload chunking.
- **Prefer fakes to mocks.** Google lists that as "strongly recommended" ([recommendations](https://developer.android.com/topic/architecture/recommendations)).

### 5.5 Screenshot tests: which run on the JVM
All three run host-side, with no emulator:

| | Compose Preview Screenshot Testing (official) | Roborazzi | Paparazzi |
|---|---|---|---|
| Engine | layoutlib (host). "host-side screenshot tests" ([doc](https://developer.android.com/studio/preview/compose-screenshot-testing)) | Robolectric native graphics on JVM ([repo](https://github.com/takahirom/roborazzi)) | layoutlib on JVM ([repo](https://github.com/cashapp/paparazzi)) |
| Status | **Experimental.** Engine `0.0.1-alpha17` ([Google Maven](https://dl.google.com/android/maven2/com/android/tools/screenshot/group-index.xml)). The standalone plugin "is no longer maintained". Use AGP 9.5 test suites (`android.experimental.testSuiteSupport=true`) ([test suites](https://developer.android.com/studio/preview/compose-screenshot-testing-with-testsuites)) | **1.79.0** (2026-11-12), frequent releases, 1.1k★. Used by Now in Android | **2.0.0-alpha05.1** (2026-09-28). The last stable, 1.3.5, predates AGP 9. 2.6k★ |
| Tasks | `update{Suite}{Target}{Variant}TestSuite` / `test…TestSuite` | `recordRoborazziDebug` / `verifyRoborazziDebug` / `compareRoborazziDebug` | `recordPaparazziDebug` / `verifyPaparazziDebug` |
| Input | `@PreviewTest` + `@Preview` in a `screenshotTest` source set | Robolectric tests, or auto-generated from `@Preview`s via ComposablePreviewScanner | JUnit rule |
| Interaction before capture | no | **yes** (it is a Robolectric test) | no |
| Agent-readable extras | HTML report | **`*.uitree.json` sidecar** with deterministic bounds and semantics (`-Proborazzi.dumpUiTree=true`), meant "to let an AI agent prove its UI fixes"; a JSON diff on compare; optional AI image assertions (Gemini/OpenAI) | HTML report |

**Pick Roborazzi.** It's the most mature, it also captures after clicks, and its grep-able UI tree lets an agent check that "8 dp more padding" really landed. That's something agents get wrong from pixels alone ([Roborazzi README](https://github.com/takahirom/roborazzi)). Keep an eye on CPST. Home Assistant already runs it through AGP test suites (`:app:testFullDebugScreenshotTestDefaultTestSuite`, [pr.yml](https://github.com/home-assistant/android/blob/main/.github/workflows/pr.yml)), so switching later is cheap.

**Two caveats:**
- **MapLibre views won't render in layoutlib or Robolectric.** Guard map composables with `LocalInspectionMode` and a placeholder in previews and screenshot tests, as Paparazzi's README advises for `GoogleMap()` **[inferred for MapLibre]**.
- **Record baselines on one OS.** Now in Android's `AGENTS.md` says "Screenshot tests are generated by CI, so they shouldn't be checked into the repo from a workstation" ([NiA AGENTS.md](https://github.com/android/nowinandroid/blob/main/AGENTS.md)).

### 5.6 Compose UI tests: Robolectric and Gradle Managed Devices
- **Robolectric 4.18.1** (2026-11-18) supports SDK 37 (since 4.17) and runs `createComposeRule()` tests in `src/test` on the JVM ([4.17 notes](https://github.com/robolectric/robolectric/releases/tag/robolectric-4.17), [4.18 notes](https://github.com/robolectric/robolectric/releases/tag/robolectric-4.18), [Robolectric guide](https://developer.android.com/training/testing/local-tests/robolectric)). Its minimum SDK is now 24.
- **Gradle Managed Devices** handle instrumented tests:
  - Declare devices under `testOptions.managedDevices.localDevices` and run `./gradlew <device><Variant>AndroidTest`.
  - On CI without a GPU, add `-Pandroid.testoptions.manageddevices.emulator.gpu=swiftshader_indirect`.
  - ATD images are lighter, but they can't run hardware-rendered screenshot tests ([GMD](https://developer.android.com/studio/test/managed-devices)).
- **When to use which:** instrumented tests are slow. Keep them for what the JVM can't fake: WorkManager plus the real MediaStore and GPS-original read, and the camera. Everything else goes to Robolectric. **[inferred]**

### 5.7 Running the app on the emulator
1. **Start a headless emulator.** Run `android emulator create medium_phone` once, then `android emulator start <name> --headless` ([notes](https://developer.android.com/tools/agents/android-cli/release-notes)). The raw equivalent is `emulator @avd -no-window -no-snapshot-save -no-boot-anim -gpu swiftshader_indirect` ([emulator CLI](https://developer.android.com/studio/run/emulator-commandline)). Wait for `adb wait-for-device shell getprop sys.boot_completed` to return 1. **[inferred]**
2. **Install and launch.** Run `adb shell am force-stop <pkg>` first (the curitiba "Updating…" pitfall), then `android run :app`.
3. **Look.** `android layout --pretty -o ui.json` gives the UI tree. For a screenshot, use `android screen capture -o s.png` or `adb exec-out screencap -p > s.png` ([adb](https://developer.android.com/tools/adb)). The Read tool can open PNGs, so Claude can look at them directly.
4. **Act.** Use `android input tap text="Enviar"` (selector-based), or `android screen resolve` for elements found only by vision.
5. **Local backend.** Run `adb reverse tcp:8080 tcp:8080`, or use `10.0.2.2` ([emulator networking](https://developer.android.com/studio/run/emulator-networking)). curitiba found `adb reverse` reliable.
6. **Logs.** `adb logcat -d -t 300 *:W` or a tagged filter. **[inferred]**

## 6. Recommended architecture and stack

Google's current "strongly recommended" list:
- clear UI and data layers with repositories;
- coroutines and Flows;
- UDF with ViewModels exposing `uiState: StateFlow` built with `stateIn(WhileSubscribed(5_000))`;
- `collectAsStateWithLifecycle`;
- no events sent from the ViewModel to the UI;
- a single activity "Use Navigation 3";
- Compose for all UI;
- dependency injection, with Hilt "Recommended" once there are several ViewModels, WorkManager or back-stack-scoped ViewModels ([recommendations](https://developer.android.com/topic/architecture/recommendations)).

albums has all three of those, so Hilt applies.

| Area | Pick (version) | Why it's easiest for agents to get right |
|---|---|---|
| Modules | `:app`, `:core:model`, `:core:network` (generated client), `:core:data`, `:core:database`, `:core:designsystem`, `:feature:*` as they appear, plus `build-logic` convention plugins | Small apps may use packages ([recommendations](https://developer.android.com/topic/architecture/recommendations)). A few modules give agents hard boundaries, and the compiler enforces them. Keep it shallow, since JetBrains warns that complex projects make agents "lose track" **[inferred]**. Convention plugins follow NiA's `build-logic/convention` ([NiA](https://github.com/android/nowinandroid)) |
| UI state | `ViewModel` + `StateFlow<UiState>` (sealed/data class), lifecycle **2.11.1** | The most-documented pattern; NiA and Google samples use it |
| Navigation | **Navigation 3 1.2.2** + `lifecycle-viewmodel-navigation3` 2.11.1 (+ `material3-adaptive-navigation3` 1.3.0 for tablets) | Google now recommends it by name. NiA migrated, including Nav3 deep links (merged 2026-10-20), and there is an official `navigation-3` skill plus [nav3-recipes](https://github.com/android/nav3-recipes). The back stack is a plain list, so it is easy to test. **Risk:** older training data is Nav2-heavy, so load the skill **[inferred]** |
| DI | **Hilt 2.60.1** with KSP, `androidx.hilt:hilt-lifecycle-viewmodel-compose` 1.4.0, `hilt-work` | Google's recommendation. Compile-time errors catch wiring mistakes; Koin (4.2.2) fails at runtime. Hilt supports KSP ([dagger KSP](https://dagger.dev/dev-guide/ksp)), which is required because kapt is incompatible with built-in Kotlin |
| Database | **Room 3.0.3** (`androidx.room3`, KSP-only, coroutines-only, needs a `SQLiteDriver`, e.g. `androidx.sqlite:sqlite-bundled` 2.7.1), with the `androidx.room3` Gradle plugin and checked-in schemas | Stable since 2026-07-01, and Home Assistant already ships it. Agents will reach for `androidx.room.*` imports and `runInTransaction`; the compiler catches both at once, and `AGENTS.md` should say so ([Room 3 notes](https://developer.android.com/jetpack/androidx/releases/room3)). Fallback: Room 2.8.5 if Room 3 fights a library **[inferred]** |
| Key-value | DataStore Preferences **1.3.0** | Standard. The token stays in the Keystore-encrypted store as in curitiba |
| Background | WorkManager **2.12.0** (minSdk now 24) | Port curitiba's `UploadWorker` (16 MB parts, foreground notification) as is |
| HTTP | **Retrofit 3.0.0** + `converter-kotlinx-serialization` 3.0.0 + **OkHttp 5.5.1**; plain OkHttp for presigned R2 part uploads | The most public Android examples (NiA, Home Assistant). openapi-generator's `jvm-retrofit2` emits it. Ktor 3.6.2 is the alternative (`jvm-ktor` target) if KMP ever matters, which it doesn't with SwiftUI on iOS **[inferred]** |
| JSON | kotlinx.serialization **1.13.0** (`ignoreUnknownKeys = true`, `explicitNulls = false`) | Matches curitiba and the generator. The "add fields, never rename" API rule needs `ignoreUnknownKeys` **[inferred]** |
| Images | Coil **3.6.3** (`coil-compose`, `coil-network-okhttp`, `coil-video`) | Same as curitiba. Cache keys must ignore the R2 signature (pitfall) |
| Video | Media3 **1.11.1** (`media3-exoplayer`, `media3-ui-compose`) | The official player ([Media3](https://developer.android.com/media/media3/exoplayer)). Reels: one player, re-bound on page change **[inferred]** |
| Picking media | Photo picker (`PickMultipleVisualMedia`, activity 1.13.0), then the MediaStore original with `ACCESS_MEDIA_LOCATION` + `setRequireOriginal` for GPS | The picker is the official flow ([photo picker](https://developer.android.com/training/data-storage/shared/photo-picker)). Its doc doesn't mention location. curitiba found picker URIs lose GPS, so it keeps the MediaStore path. HDR→SDR transcoding is off unless requested, which is right for originals. Call `takePersistableUriPermission` for long background uploads (same doc) |
| Camera | CameraX **1.7.0** (`camera-compose`) | Official skill `camerax`; lifecycle-aware |
| Maps | MapLibre Android **13.8.0** (`org.maplibre.gl:android-sdk`) | Same as curitiba. **Pin 13.8.0:** Maven Central's `latest` is the `2026.11.2-globe` pre-release ([releases](https://github.com/maplibre/maplibre-native/releases)) |
| Location | `play-services-location` 21.4.0 | Same as curitiba |
| Build config | Version catalog `gradle/libs.versions.toml` + convention plugins | Agents edit one TOML. Google documents catalogs ([migrate to catalogs](https://developer.android.com/build/migrate-to-catalogs)) |
| SDK levels | compileSdk 37, targetSdk 37, **minSdk 26** | Play requires target ≥ 36 for new apps and updates since 2026-08-31 ([target SDK](https://developer.android.com/google/play/requirements/target-sdk)). AndroidX is moving to minSdk 24 from July 2026 ([AndroidX notes](https://developer.android.com/jetpack/androidx/versions/all-channel)). 26 keeps curitiba's floor (adaptive icons, `java.time`) **[inferred]** |
| Release | R8 full mode, arm64-v8a only, `useLegacyPackaging = true` | Carried over from curitiba. R8 is "strongly recommended" |

## 7. Generating the API client from the Go OpenAPI spec

- **openapi-generator 7.28.0** (2026-11-26, 26.9k★) has a `kotlin` generator:
  - Libraries: `jvm-ktor`, `jvm-okhttp4` (default), `jvm-retrofit2`, `multiplatform` and others.
  - `serializationLibrary`: `moshi` (default), `gson`, `jackson` or `kotlinx_serialization`.
  - `useCoroutines` applies only to retrofit2.
  - `dateLibrary` can be `kotlinx-datetime`, among others ([kotlin generator](https://openapi-generator.tech/docs/generators/kotlin)).
  - The repo ships samples `kotlin-retrofit2-kotlinx_serialization` and `kotlin-jvm-ktor-kotlinx_serialization` ([samples](https://github.com/OpenAPITools/openapi-generator/tree/master/samples/client/petstore)).
  - The Gradle plugin `org.openapi.generator` is at 7.28.0 on the Gradle Plugin Portal. Its Maven Central copy stopped at 7.14.0, so resolve it from the portal.
- **Recommended config:** `generatorName = "kotlin"`, `library = "jvm-retrofit2"`, `serializationLibrary = "kotlinx_serialization"`, `useCoroutines = true`, `dateLibrary = "kotlinx-datetime"` **[unverified combination; prove it on day 1]**, `enumUnknownDefaultCase = true`, `omitGradleWrapper = true`, `modelPackage`/`apiPackage` under `…core.network.gen`.
- **Generator caveats:**
  - With kotlinx, `enumUnknownDefaultCase` covers only string enums.
  - `generateOneOfAnyOfWrappers` works only with retrofit2 + gson or kotlinx ([doc](https://openapi-generator.tech/docs/generators/kotlin)).
  - So keep the Go schema simple: string enums, no `oneOf` on the hot paths. **[inferred]**
- **Where it lives:** generate into `core/network/build/generated/openapi` from a task wired before `compileKotlin`. Don't check generated code in; check in the **spec**. Agents then never hand-edit generated files, and reviews stay small. **[inferred]**
- **Alternative: [Fabrikt](https://github.com/fabrikt-io/fabrikt)** 29.2.0 (2026-11-22, 297★). It generates kotlinx.serialization data classes plus a Ktor client, with some OpenAPI 3.1 handling. Use it if openapi-generator's output fights kotlinx.
- **Go side:** two options; compare them in the backend note.
  - Code-first: [huma](https://github.com/danielgtaylor/huma) v2.41.0, 4.6k★, which emits OpenAPI 3.1.
  - Spec-first: [oapi-codegen](https://github.com/oapi-codegen/oapi-codegen) v2.9.0, 8.7k★.

  How well openapi-generator handles 3.1 input, and whether huma can emit 3.0, is **[unverified]**.
- **Keeping it checked in CI:**
  1. `go run ./cmd/openapi > api/openapi.yaml && git diff --exit-code api/openapi.yaml`, so the spec matches the code.
  2. Then `./gradlew :core:network:compileDebugKotlin`, so the client still compiles.
  3. Optionally, a breaking-change diff against `main` to enforce add-only, since old APKs stay on phones (curitiba's "API changes" rule). The tool choice is open.

  This is the same pattern as curitiba's "CI fails if `Tokens.kt` is stale". **[inferred]**

## 8. Agent guidance files

- **Format:** one `AGENTS.md` at `android/` or at the repo root, with `CLAUDE.md` = `@AGENTS.md` only if Claude-specific additions are needed. Claude reads `AGENTS.md` alone when no `CLAUDE.md` exists ([memory](https://code.claude.com/docs/en/memory)).
- **Size:** keep it under 200 lines. Move "only matters for one area" rules to `.claude/rules/*.md` with `paths:`, and multi-step procedures to skills in `.agents/skills/` or `.claude/skills/`. Home Assistant's file is mostly a list of its ten project skills ([HA AGENTS.md](https://github.com/home-assistant/android/blob/main/AGENTS.md)).
- **What to include, from the six well-known Android repos that ship one:**

  | Repo | ★ | What its file does well |
  |---|---|---|
  | [android/nowinandroid](https://github.com/android/nowinandroid/blob/main/AGENTS.md) | 22.1k | Architecture in 10 lines, variant-aware commands (`assembleDemoDebug`, `verifyRoborazziDemoDebug`, GMD task names), test conventions (Turbine, Truth, fakes), and "screenshots are generated by CI" |
  | [home-assistant/android](https://github.com/home-assistant/android/blob/main/AGENTS.md) | 4.1k | An "Essential Commands" block that matches CI exactly (`ktlintFormat`, `detektMain`, `lint`, screenshot test-suite task, lockfiles), hard style rules ("inject `kotlin.time.Clock`", constants instead of magic numbers), skills index, and an AI policy |
  | [element-hq/element-x-android](https://github.com/element-hq/element-x-android/blob/develop/AGENTS.md) | 2.5k | Rules on PII and logging, string-resource naming, "previews for all main states", "never record screenshots, CI will", and a PR size cap. Its `CLAUDE.md` is `@AGENTS.md` |
  | [thunderbird/thunderbird-android](https://github.com/thunderbird/thunderbird-android/blob/main/AGENTS.md) | 14.3k | A required workflow (understand, research ADRs, change, verify), module types (`feature:*:api/internal`), and "do NOT guess" |
  | [duckduckgo/Android](https://github.com/duckduckgo/Android), [wikimedia/apps-android-wikipedia](https://github.com/wikimedia/apps-android-wikipedia) | 4.9k / 3.1k | Both ship `AGENTS.md` and `CLAUDE.md` (not reviewed in depth) |

- **Template for albums (sections):**
  1. **What it is.** One paragraph, plus a pointer to `GLOSSARY.md` and `docs/adr/`.
  2. **Verify commands, in order.** These are copy-paste exact and match CI (see §9).
  3. **Architecture rules:**
     - UDF, `uiState: StateFlow`, no ViewModel→UI events;
     - Navigation 3, with keys as `@Serializable` `NavKey`s;
     - Hilt + KSP;
     - Room 3 (`androidx.room3`, suspend DAOs);
     - the generated API client is read-only;
     - add-only API changes.
  4. **Dependency rule.** Use stable versions only, and edit `libs.versions.toml` only. Never take Maven `latest` blindly: as of 2026-11-29 it points at MapLibre `-globe`, Koin `4.3.0-Beta1`, Robolectric `4.19-beta-1` and the Kotlin `2.5.0-RC2` Compose plugin.
  5. **UI rules:**
     - a `@Preview` for every screen state, wrapped in the app theme, using fake data and no network images;
     - guard maps with `LocalInspectionMode`;
     - add test tags on key elements so `android layout` and Roborazzi's UI tree can find them.
  6. **Emulator recipe and pitfalls.** The list in §2, verbatim.
  7. **Secrets.** Never read or print `local.properties`, `keystore.properties`, `*.jks` or `.env`.
  8. **Done means.** All verify commands pass, screenshots are reviewed, and a short note says what was checked on the emulator.

## 9. CI on GitHub Actions

Current action versions are `actions/checkout@v7.0.1`, `actions/setup-java@v6.3.0`, `gradle/actions/setup-gradle@v6.4.1`, `actions/upload-artifact@v7.0.2` and `ReactiveCircus/android-emulator-runner@v2.38.0` (GitHub releases, 2026-11-29). Pin them by SHA, as Home Assistant does ([pr.yml](https://github.com/home-assistant/android/blob/main/.github/workflows/pr.yml)).

- **`pr.yml`** (on pull requests), run on `ubuntu-latest`:
  - **`checks` job:** `./gradlew ktlintCheck :app:lintDebug --continue`, uploading SARIF.
  - **`test` job:** `./gradlew testDebugUnitTest verifyRoborazziDebug`. On failure, upload `**/build/outputs/roborazzi/**` and the test reports as artifacts so the agent (via `gh run download`) and the owner can see the diffs. NiA does the same, then auto-commits re-recorded images on a branch ([NiA Build.yaml](https://github.com/android/nowinandroid/blob/main/.github/workflows/Build.yaml)).
  - **`build` job:** `./gradlew :app:assembleDebug`, uploading the APK.
  - **`api` job:** the spec diff (§7).
  - **Optional `instrumented` job:** `android-emulator-runner` with KVM, or GMD with `-Pandroid.testoptions.manageddevices.emulator.gpu=swiftshader_indirect` ([GMD](https://developer.android.com/studio/test/managed-devices)).
- **`record-screenshots.yml`** (`workflow_dispatch`, or a PR label as in Element X): `./gradlew recordRoborazziDebug`, then commit the PNGs back. This keeps baselines Linux-rendered.
- **`release.yml`** (on tag `v*`):
  1. `echo "$KEYSTORE_B64" | base64 -d > release.jks`. GitHub documents storing binary blobs as base64 secrets ([GitHub secrets](https://docs.github.com/en/actions/security-for-github-actions/security-guides/using-secrets-in-github-actions)).
  2. Write `keystore.properties` from secrets. The existing `build.gradle.kts` pattern reads it, and must also stay optional so PR builds work without it.
  3. `./gradlew :app:assembleRelease`.
  4. `$ANDROID_HOME/build-tools/36.0.0/apksigner verify --print-certs app/build/outputs/apk/release/app-release.apk` ([apksigner](https://developer.android.com/tools/apksigner)).
  5. Attach the APK to a GitHub Release.

  Keep the keystore backup offline. Losing it means friends must uninstall ([app signing](https://developer.android.com/studio/publish/app-signing)).
- **Speed:** `setup-gradle` caches Gradle state. With `org.gradle.caching=true` and the configuration cache, PR builds stay incremental. **[inferred]**

## 10. Setup checklist for `albums/android`

### 10.1 Machine (once)
1. **Android Studio Rabbit 2**, for the SDK, emulator and JDK only. Or install via `android sdk install` with JDK 21 from Homebrew. **[inferred]**
2. **Android CLI:** `brew tap android/tap && brew install android-cli`, then `android init`, `android update`, and `echo "--no-metrics" >> ~/.androidrc` if you prefer.
3. **Claude Code plugins:**
   - `claude plugin marketplace add android/android-cli-plugin` and `claude plugin install android-cli@android-cli-plugin`;
   - `brew install JetBrains/utils/kotlin-lsp`, then `/plugin install kotlin-lsp@claude-plugins-official`.
4. **Project skills:** `android skills add navigation-3 testing-setup agp-9-upgrade camerax edge-to-edge --project=.` and `npx skills add takahirom/roborazzi`.
5. **Emulator:** `android emulator create medium_phone` (API 37 arm64 Google APIs image).

### 10.2 `gradle/libs.versions.toml` (stable versions, checked 2026-11-29)
```toml
[versions]
agp = "9.5.3"                 # Gradle wrapper 9.9.3, JDK 17+
kotlin = "2.4.21"             # compose + serialization plugins; built-in Kotlin, no kotlin-android
ksp = "2.3.14"
composeBom = "2026.11.01"     # ui/foundation/runtime 1.13.0, material3 1.5.0
activityCompose = "1.13.0"
coreKtx = "1.19.1"
lifecycle = "2.11.1"          # incl. lifecycle-viewmodel-navigation3
navigation3 = "1.2.2"
adaptiveNavigation3 = "1.3.0"
hilt = "2.60.1"
androidxHilt = "1.4.0"        # hilt-lifecycle-viewmodel-compose, hilt-work
room3 = "3.0.3"
sqliteBundled = "2.7.1"
datastore = "1.3.0"
work = "2.12.0"
retrofit = "3.0.0"            # + converter-kotlinx-serialization 3.0.0
okhttp = "5.5.1"
serialization = "1.13.0"
coroutines = "1.11.0"
coil = "3.6.3"
media3 = "1.11.1"
camerax = "1.7.0"
maplibre = "13.8.0"           # NOT 2026.x-globe pre-releases
playLocation = "21.4.0"
exifinterface = "1.4.2"
# tests and tooling
junit = "4.13.2"
robolectric = "4.18.1"
roborazzi = "1.79.0"
turbine = "1.2.1"
truth = "1.4.5"
ktlintGradle = "14.2.0"
openapiGenerator = "7.28.0"   # Gradle Plugin Portal: org.openapi.generator
```
**Plugins:**
- `com.android.application` and `com.android.library` (agp);
- `org.jetbrains.kotlin.plugin.compose` and `org.jetbrains.kotlin.plugin.serialization` (kotlin);
- `com.google.devtools.ksp`;
- `com.google.dagger.hilt.android`;
- `androidx.room3`;
- `io.github.takahirom.roborazzi`;
- `org.jlleitschuh.gradle.ktlint`;
- `org.openapi.generator`.

Optional later: `dev.detekt` 2.0.0-alpha.7 and `io.nlopez.compose.rules:detekt` 0.6.8.

**`gradle.properties`:** `org.gradle.configuration-cache=true`, `org.gradle.caching=true`, `org.gradle.parallel=true`, `org.gradle.jvmargs=-Xmx4g`. Add `roborazzi.test.verify=true` only in CI.

### 10.3 Commands an agent runs to verify a change
```bash
cd android
./gradlew ktlintFormat                                  # fix style first
./gradlew :app:assembleDebug ktlintCheck :app:lintDebug testDebugUnitTest verifyRoborazziDebug --continue
# UI changed? look at it:
android preview render :app --fqn=<pkg>.<File>Kt.<PreviewName> --component-tree -o build/preview/
#   or open build/outputs/roborazzi/*_compare.png and grep *.uitree.json for the test tag
# Needs device behaviour (upload, picker, GPS, camera, background)?
android emulator start medium_phone --headless
adb shell am force-stop app.albums.debug                # avoid the "Updating…" hang
adb reverse tcp:8080 tcp:8080                           # local Go server
android run :app
android layout --pretty -o build/ui.json
android screen capture -o build/screen.png
android input tap "text=Enviar"
adb logcat -d -t 300 '*:W'
```

## 11. Risks and open questions
1. **Android CLI is young and moves fast.** There were nine releases between April and November 2026, and some output formats changed (for example `android input` became JSON). Re-check the `android-cli` skill after `android update`, and keep raw `adb` fallbacks in `AGENTS.md`.
2. **"Latest" traps.** Agents that "update to latest" from Maven metadata will pick up pre-releases. On 2026-11-29 these were MapLibre `2026.11.2-globe`, Koin `4.3.0-Beta1`, Robolectric `4.19-beta-1`, the Kotlin `2.5.0-RC2` plugins and AGP `9.6.0-alpha07`. Add a rule: stable only, bumped by a human-approved PR, or by Renovate with pre-releases excluded. **[inferred]**
3. **Screenshot tooling is in flux.** CPST is experimental and alpha, and its plugin is deprecated after only a year. Paparazzi is alpha. Roborazzi is stable but depends on Robolectric native graphics, so baselines differ by OS; record them in CI only.
4. **Navigation 3 and Room 3 have less training data** than Nav2 and Room 2. Load the `navigation-3` skill, and point to NiA and nav3-recipes. For Room 3, the compiler catches wrong imports fast, but DAO and driver patterns may need examples in a skill. **[inferred]**
5. **No stable detekt** for Kotlin 2.4 + AGP 9. Either accept 2.0 alphas or rely on Lint + ktlint.
6. **Kotlin LSP is Alpha with experimental AGP support.** It may give false diagnostics on Android modules. If so, disable it and trust Gradle.
7. **Previews and screenshot tests can't render MapLibre, real network images or the camera.** Every screen needs a fake-data preview path. This is a design rule, not a tooling fix.
8. **The emulator GPU can't be trusted for maps** (`MapSnapshotter`), and headless emulators use software rendering. Verify map features on a real phone, through `adb` or Device Streaming.
9. **OpenAPI 3.1 vs openapi-generator, and the date-library and kotlinx combination,** are unverified. Prototype the client against the first real Go spec before building features on it.
10. **Journeys and `mobile-mcp` cost tokens per run** and aren't deterministic. Keep them out of the merge gate.
11. **The release keystore lives only on the Mac today.** Moving signing to CI means putting it in GitHub secrets. Decide whether that is acceptable, or keep signing local (`./gradlew assembleRelease` on the Mac) and let CI build unsigned. **[open]**
12. **Google's agent speed-up figures** (77% faster with `android preview`, LeakCanary 2× faster) are vendor-reported.

## 12. Sources
- curitiba-trip (local): `android/README.md`, `android/PLAN.md`, `AGENTS.md` ("Known pitfalls"), `android/app/build.gradle.kts`, `android/gradle/libs.versions.toml`
- Android CLI and skills: [overview](https://developer.android.com/tools/agents/android-cli) · [command reference](https://developer.android.com/tools/agents/android-cli/commands) · [release notes](https://developer.android.com/tools/agents/android-cli/release-notes) · [download](https://developer.android.com/tools/agents/android-cli/download) · [agent plugins](https://developer.android.com/tools/agents/android-cli/agent-plugins) · [preview render](https://developer.android.com/tools/agents/android-cli/commands/preview_render) · [preview](https://developer.android.com/tools/agents/android-cli/commands/preview) · [layout](https://developer.android.com/tools/agents/android-cli/commands/layout) · [screen](https://developer.android.com/tools/agents/android-cli/commands/screen) · [Journeys](https://developer.android.com/tools/agents/android-cli/journeys) · [CLI llms.txt](https://developer.android.com/tools/agents/android-cli/llms.txt) · [skills catalog](https://developer.android.com/tools/agents/android-skills/browse) · [android/skills](https://github.com/android/skills) · [android/android-cli-plugin](https://github.com/android/android-cli-plugin)
- Android blog: [Android CLI 1.0 (2026-05-19)](https://developer.android.com/blog/posts/android-cli-now-stable-1-accelerate-developing-for-android-using-any-agent) · [Device Streaming + skills (2026-10-02)](https://developer.android.com/blog/posts/android-cli-device-streaming-and-skills) · [BYOA (2026-09-24)](https://developer.android.com/blog/posts/build-your-way-use-any-ai-agent-of-your-choice-in-android-studio) · [Rabbit 2 stable (2026-10-28)](https://developer.android.com/blog/posts/ai-agents-android-studio-integration) · [ADS 2026 tools (2026-10-28)](https://developer.android.com/blog/posts/android-dev-summit-26-developer-tools-performance) · [blog llms.txt](https://developer.android.com/blog/llms.txt)
- Android Studio and build: [Studio releases](https://developer.android.com/studio/releases) · [Add an MCP server](https://developer.android.com/studio/gemini/add-mcp-server) · [AGP 9.5 notes](https://developer.android.com/build/releases/gradle-plugin) · [Built-in Kotlin](https://developer.android.com/build/migrate-to-built-in-kotlin) · [Migrate to KSP](https://developer.android.com/build/migrate-to-ksp) · [Version catalogs](https://developer.android.com/build/migrate-to-catalogs) · [Optimize build](https://developer.android.com/build/optimize-your-build) · [Gradle configuration cache](https://docs.gradle.org/current/userguide/configuration_cache_enabling.html) · [Gradle releases](https://github.com/gradle/gradle/releases)
- Testing: [CPST](https://developer.android.com/studio/preview/compose-screenshot-testing) · [CPST with AGP test suites](https://developer.android.com/studio/preview/compose-screenshot-testing-with-testsuites) · [screenshot engine versions](https://dl.google.com/android/maven2/com/android/tools/screenshot/group-index.xml) · [Roborazzi](https://github.com/takahirom/roborazzi) · [Paparazzi](https://github.com/cashapp/paparazzi) · [Robolectric 4.17](https://github.com/robolectric/robolectric/releases/tag/robolectric-4.17) · [Robolectric 4.18](https://github.com/robolectric/robolectric/releases/tag/robolectric-4.18) · [Robolectric guide](https://developer.android.com/training/testing/local-tests/robolectric) · [Compose testing](https://developer.android.com/develop/ui/compose/testing) · [Gradle Managed Devices](https://developer.android.com/studio/test/managed-devices) · [UI Automator](https://developer.android.com/training/testing/other-components/ui-automator) · [Maestro](https://github.com/mobile-dev-inc/Maestro)
- Emulator and adb: [emulator command line](https://developer.android.com/studio/run/emulator-commandline) · [emulator networking](https://developer.android.com/studio/run/emulator-networking) · [adb](https://developer.android.com/tools/adb)
- Lint/style: [Android Lint](https://developer.android.com/studio/write/lint) · [detekt compatibility](https://detekt.dev/docs/introduction/compatibility/) · [ktlint-gradle](https://github.com/JLLeitschuh/ktlint-gradle) · [ktlint releases](https://github.com/pinterest/ktlint/releases) · [compose-rules](https://mrmans0n.github.io/compose-rules/)
- Architecture and libraries: [architecture recommendations](https://developer.android.com/topic/architecture/recommendations) · [modularization](https://developer.android.com/topic/modularization) · [Navigation 3](https://developer.android.com/guide/navigation/navigation-3) · [nav3-recipes](https://github.com/android/nav3-recipes) · [Room 3 release notes](https://developer.android.com/jetpack/androidx/releases/room3) · [DataStore](https://developer.android.com/topic/libraries/architecture/datastore) · [WorkManager](https://developer.android.com/develop/background-work/background-tasks/persistent) · [AndroidX recent releases (minSdk 24)](https://developer.android.com/jetpack/androidx/versions/all-channel) · [Compose BOM mapping](https://developer.android.com/develop/ui/compose/bom/bom-mapping) · [Dagger/Hilt KSP](https://dagger.dev/dev-guide/ksp) · [Koin](https://insert-koin.io/docs/reference/koin-android/start) · [Ktor client](https://ktor.io/docs/client-create-new-application.html) · [Coil Compose](https://coil-kt.github.io/coil/compose/) · [Media3 ExoPlayer](https://developer.android.com/media/media3/exoplayer) · [CameraX](https://developer.android.com/media/camera/camerax) · [photo picker](https://developer.android.com/training/data-storage/shared/photo-picker) · [shared media](https://developer.android.com/training/data-storage/shared/media) · [MapLibre Native releases](https://github.com/maplibre/maplibre-native/releases) · [target SDK requirements](https://developer.android.com/google/play/requirements/target-sdk)
- Versions: Google Maven `group-index.xml` (androidx.compose, navigation3, lifecycle, room3, datastore, work, media3, camera, hilt, com.android.tools.build) · Maven Central `maven-metadata.xml` (okhttp, retrofit, coil3, hilt, koin, robolectric, roborazzi, paparazzi, kotlinx-serialization, ktor, maplibre, detekt, ktlint, ksp) · Gradle Plugin Portal (org.openapi.generator, ktlint-gradle, detekt 1.x, spotless) · GitHub releases ([kotlin](https://github.com/JetBrains/kotlin/releases), [ksp](https://github.com/google/ksp/releases), [dagger](https://github.com/google/dagger/releases), [ktor](https://github.com/ktorio/ktor/releases), [openapi-generator](https://github.com/OpenAPITools/openapi-generator/releases), [fabrikt](https://github.com/fabrikt-io/fabrikt/releases), [android-emulator-runner](https://github.com/ReactiveCircus/android-emulator-runner))
- API client: [openapi-generator kotlin](https://openapi-generator.tech/docs/generators/kotlin) · [Gradle plugin](https://openapi-generator.tech/docs/plugins) · [petstore samples](https://github.com/OpenAPITools/openapi-generator/tree/master/samples/client/petstore) · [Fabrikt](https://github.com/fabrikt-io/fabrikt) · [huma](https://github.com/danielgtaylor/huma) · [oapi-codegen](https://github.com/oapi-codegen/oapi-codegen) · [ogen](https://github.com/ogen-go/ogen)
- Claude Code: [docs index](https://code.claude.com/docs/llms.txt) · [memory / AGENTS.md](https://code.claude.com/docs/en/memory) · [code intelligence](https://code.claude.com/docs/en/plugins/code-intelligence) · [plugin reference](https://code.claude.com/docs/en/plugins-reference) · [hooks guide](https://code.claude.com/docs/en/hooks-guide.md) · [iOS simulator (Desktop)](https://code.claude.com/docs/en/desktop-ios-simulator) · [mobile](https://code.claude.com/docs/en/mobile.md) · [Kotlin/kotlin-lsp](https://github.com/Kotlin/kotlin-lsp) · [Kotlin/kotlin-agent-skills](https://github.com/Kotlin/kotlin-agent-skills) · [anthropics/claude-plugins-official](https://github.com/anthropics/claude-plugins-official)
- MCP servers: [mobile-next/mobile-mcp](https://github.com/mobile-next/mobile-mcp) · [minhalvp/android-mcp-server](https://github.com/minhalvp/android-mcp-server)
- Example repos: [Now in Android AGENTS.md](https://github.com/android/nowinandroid/blob/main/AGENTS.md) · [NiA Build.yaml](https://github.com/android/nowinandroid/blob/main/.github/workflows/Build.yaml) · [Home Assistant AGENTS.md](https://github.com/home-assistant/android/blob/main/AGENTS.md) · [HA pr.yml](https://github.com/home-assistant/android/blob/main/.github/workflows/pr.yml) · [HA gradle.properties](https://github.com/home-assistant/android/blob/main/gradle.properties) · [HA libs.versions.toml](https://github.com/home-assistant/android/blob/main/gradle/libs.versions.toml) · [Element X AGENTS.md](https://github.com/element-hq/element-x-android/blob/develop/AGENTS.md) · [Thunderbird AGENTS.md](https://github.com/thunderbird/thunderbird-android/blob/main/AGENTS.md) · [DuckDuckGo Android](https://github.com/duckduckgo/Android) · [Wikipedia Android](https://github.com/wikimedia/apps-android-wikipedia)
- CI and signing: [GitHub Actions secrets](https://docs.github.com/en/actions/security-for-github-actions/security-guides/using-secrets-in-github-actions) · [app signing](https://developer.android.com/studio/publish/app-signing) · [apksigner](https://developer.android.com/tools/apksigner) · [android-emulator-runner](https://github.com/ReactiveCircus/android-emulator-runner)
- Secondary: [runtimewire on a Claude Desktop Android emulator (unconfirmed)](https://runtimewire.com/article/claude-desktop-is-ready-to-test-android-apps-whenever-anthropic-flips-the-switch)
