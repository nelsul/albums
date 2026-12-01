# Albums (full app): what it adds over Albums Lite

> **Plan (2026-11-30).** The full Albums app targets **Android 16+** (Android 17 features behind version checks) and **iOS 26+**. It shares the API and the client cores (`android/core`, `ios/AlbumsKit`) with Albums Lite, and replaces only the UI layer. Lite is built for weak phones: Android 11 at 360×640 dp, and iPhone 8 with 2 GB on iOS 16. The full app drops Lite's compromises and uses what newer systems offer.

This is a planning note, not research checked against sources. The API names come from memory. Before building, check them in the current docs, especially Android 16's embedded photo picker and iOS 26's `BGContinuedProcessingTask`. Items marked **[server]** need API work first, and **[accounts]** needs changes in [nelsul/accounts](https://github.com/nelsul/accounts).

## What stays the same

- The JSON API ([api/API.md](../../api/API.md)), the uploader, feeds, invites, notifications and saving originals, all in `:core` / `AlbumsKit`.
- The design rules in [AGENTS.md](../../AGENTS.md). Outside albums the app follows Apple Invites, and each album kind has its own look inside the album. All text is in pt-BR, and touch targets are at least 44.
- On Android, the full app is a new `:full` module next to `:lite`. On iOS, it's a new target with an iOS 26 floor.

## 1. Look and motion

| | Lite today | Full app |
|---|---|---|
| Glass | Android: a translucent tint, with backdrops from a 24 px decode of the cover stretched out (no blur before Android 12). iOS: Liquid Glass only when available, plus a classic fallback. | Android: live blur (`RenderEffect`) and AGSL shaders for highlights. iOS: native Liquid Glass everywhere (`GlassEffectContainer`, buttons that merge and split, a tab bar that shrinks while scrolling). |
| Opening a photo | The viewer just appears. | The grid tile grows into the full-screen photo and shrinks back. Android: Compose shared elements with predictive back. iOS: `.navigationTransition(.zoom)`. |
| Scrolling | Plain, to stay cheap. | Parallax on the album cover, day tickets reacting to the scroll (`scrollTransition` on iOS), and smooth 120 Hz. |
| Fonts | System sans (`Type` is the one place to change). | Inter and Bricolage Grotesque. This could also go to Lite. |
| Album kinds | Only trips have their own look (blue, tactile buttons, stickers, boarding-pass days). | The other kinds get theirs: wedding (paper, serif, gold), birthday (confetti), day out (sky tones), night out (neon). This could also go to Lite. |

## 2. The gallery: pinch to zoom, like Apple Photos

The full app only; Lite keeps its fixed 3-column grid (decided 2026-11-30). In Apple Photos, a pinch on the library goes from 3 columns out to a dense mosaic labeled by year, and in to one photo per row with the date at the top. The album grid behaves the same way:

| Level | What shows | Images used |
|---|---|---|
| 1 column | The whole photo, not cropped, with "Dia 6 · sáb, 16 nov" pinned at the top while scrolling. | The display version (up to 1600 px). The API already gives `width`/`height`, so the space is reserved before it loads. |
| 3 columns | Today's grid. | The 480 px thumbnail. |
| 5 columns | A denser grid. | The thumbnail, decoded smaller. |
| Mosaic (~20 columns) | The whole album in one screen, labeled by day (the trip's "Dia N"). | The ~24 px `placeholder` data URI already in every feed item: the mosaic shows at once, with nothing downloaded. |

- **The gesture:** the photo under the fingers stays in place while the grid grows or shrinks around it. When the fingers let go, the grid snaps to the nearest level. A pinch in past 1 column opens the photo, joining the zoom transition in §1.
- **Performance:** the mosaic is drawn on one `Canvas`, not thousands of views.
- **Android:**
  - A pinch detector that shares touches with the grid's scroll (`pointerInput`).
  - `LazyVerticalGrid` with `GridCells.Fixed(n)`, scaled with `graphicsLayer` during the pinch, then switched to the new count with `Modifier.animateItem()`.
  - The mosaic in a `Canvas`.
- **iOS:**
  - `MagnifyGesture` together with the `ScrollView`.
  - `scaleEffect` anchored at the pinch during the gesture, then the new column count.
  - `scrollPosition` to keep the anchored photo in place.
  - The mosaic in a `Canvas`.
- **No server change is needed.**

## 3. Photos and video

- **HDR [server].** iPhone HEIC photos and 4K/60 HDR video lose their brightness in today's 1600 px JPEG display version. The full app could show it:
  - Android: Ultra HDR images and Media3 for HDR video.
  - iOS: `allowedDynamicRange(.high)`.
  - The server needs a display version that keeps the gain map (HEIC or AVIF), and maybe HLS for video.
- **Sharper viewing:** decode close to the screen's resolution, and zoom into the original. Lite caps at 1600 px for memory.
- **The trip map [server].** Originals keep their GPS, so the paper map with a dotted route from the design canvas can become a real map, with photos as pins on the day they were taken. MapKit on iOS, Maps Compose on Android. The API has to expose the coordinates.
- **Faster picking:**
  - Drag a finger across the grid to select many photos.
  - An embedded photo picker inside the album: `.photosPickerStyle(.inline)` on iOS, the embedded picker on Android.

## 4. Uploads and background work

- **Progress on the lock screen.**
  - Android 16: progress-centric notifications (`Notification.ProgressStyle`) and Live Updates.
  - iOS: a Live Activity in the Dynamic Island, such as "Enviando 12 de 40".
- **Long uploads.**
  - Android: user-initiated data transfer jobs (Android 14+) instead of plain WorkManager.
  - iOS 26: `BGContinuedProcessingTask` for work the person started (preparing and sending), with the system's own progress UI. It works alongside the background `URLSession` that Lite already uses.
- **Push notifications [server].**
  - Today Android checks every ~15 minutes (`NotificationCheck`), and iOS shows notifications only inside the app.
  - With FCM and APNs, likes, comments, invites and requests to join arrive at once.
  - The API needs device tokens and a sender, plus the FCM key and the Apple key. Once built, Lite gets it too.

## 5. The system around the app

- **Widgets:** "the photo of the day from the trip" and "Dia 6 de 12" (Glance on Android, interactive WidgetKit on iOS).
- **Share into an album:** from the gallery or the camera through the system share sheet (a Share Extension on iOS, a share target on Android).
- **Shortcuts and Siri:** App Intents such as "Adicionar fotos à viagem de Floripa", and albums in system search.
- **Passkeys [accounts]:** sign in with a passkey besides the email code (Credential Manager on Android, AuthenticationServices on iOS). This could also go to Lite.

## 6. Large screens

- **Android:** apps targeting API 36 can no longer lock orientation or size on tablets and foldables. The full app needs adaptive layouts: grid and photo side by side, or album list and album.
- **iOS:** the same applies to iPad and to iOS 26's resizable windows.

## 7. Code

- **iOS 26:**
  - `@Observable` instead of `ObservableObject`, so fewer views redraw.
  - SwiftData for an offline copy of feeds.
  - `#Preview` for faster screen work.
- **Android 16:** current APIs with no `SDK_INT` checks, in the `:full` module, reusing `:core`.

## 8. Maybe later

- **On-device AI:** a summary of each trip day, suggested captions, and "best photos of the day".
- **How:** Foundation Models on iOS 26, Gemini Nano on Android.
- **Why later:** only some phones support it, so it's an extra, not a base.

## Suggested order

1. **The base:** the `:full` module and the iOS 26 target on the shared cores, with real glass and the brand fonts.
2. **Push** (server, then both apps). It helps Lite too.
3. **The grid-to-photo zoom transition**, predictive back, and upload progress on the lock screen and in the Dynamic Island.
4. **Pinch to zoom in the gallery** (§2).
5. **HDR** (server, then both apps).
6. **Large-screen layouts.** Required on Android 16.
7. **Looks for the other album kinds.**
8. **The trip map, widgets, and sharing into an album.**
9. **Passkeys** (accounts) and **AI.**

**Not tied to the OS version, so these could also reach Lite:**
- the fonts;
- push;
- the other album kinds' looks;
- the trip map;
- passkeys.

Lite keeps its fixed grid.
