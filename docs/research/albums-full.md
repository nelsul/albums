# Albums (full app): what it adds over Albums Lite

> **2026-12-19: the full app is the only app, on both systems.** Its floor went from iOS 26 to iOS 16 and from Android 16 to Android 11 (friends use an iPhone 8 and 8 Plus), and Albums Lite was removed from both. What only newer systems have is behind `ios/Albums/UI/Compat.swift` and Android's version checks; iOS maps are MapKit's `MKMapView` (`MapCanvas`), the same on every system; how heavy the app is follows the phone and the person (`Tuning`, Perfil › Desempenho, on both). Where the plan below says "iOS 26" or "Android 16", read "where the system has it", and where it says "Lite", read "what the app does on old phones".

> **Plan (2026-11-30).** The full Albums app targets **Android 16+** (Android 17 features behind version checks) and **iOS 26+**. It shares the API and the client cores (`android/core`, `ios/AlbumsKit`) with Albums Lite, and replaces only the UI layer. Lite is built for weak phones: Android 11 at 360×640 dp, and iPhone 8 with 2 GB on iOS 16. The full app drops Lite's compromises and uses what newer systems offer.

This is a planning note, not research checked against sources. The API names come from memory. Before building, check them in the current docs, especially Android 16's embedded photo picker and iOS 26's `BGContinuedProcessingTask`. Items marked **[server]** need API work first, and **[accounts]** needs changes in [nelsul/accounts](https://github.com/nelsul/accounts).

## Where it stands

- **iOS** (`ios/Albums/`, iOS 16 and later): the features of Lite, plus:
  - the brand fonts (Inter and Bricolage Grotesque, in `Albums/Resources/Fonts`, SIL OFL);
  - Liquid Glass tab bar (Início, Atividade, Amigos) on iOS 26, the photo growing out of its tile and back on iOS 18;
  - the pinch gallery (§2): 1, 3 and 5 columns and the mosaic, with a menu for the same levels; the last level is remembered;
  - the photo map (photos with GPS as pins, by day), on Apple's map;
  - the Roteiro (§4), on Apple's map with Apple's free routes between stops.
  - the gallery levels 1 to 15 per row (UIKit), the photo zooming out of its tile, Reels-style photos and videos;
  - each album kind's look (wedding, birthday, day out, night out, Christmas);
  - the home as a feed: the albums in a row of framed cards, then every album's photos and videos newest first, each in its album kind's frame (`GET /api/feed`);
  - push notifications, the upload Live Activity, `BGContinuedProcessingTask`, the share extension (Maps links into the Roteiro), the trip widget, Siri and Shortcuts, and iPad;
  - its own icon;
  - Perfil › Desempenho (`Tuning`): Leve, Equilibrado or Completo, and each piece by itself (photo quality, pictures in memory, visual effects, videos that start by themselves, maps). An iPhone with less than 3.5 GB of memory starts on Leve.
  Not yet: HDR (§3, the server's media pipeline), passkeys (the account service and an associated-domains entitlement), the privacy manifest, TestFlight, UI tests and an accessibility pass.
- **Android** (`android/full`, Android 11 and later): the same as iOS (the home feed and Perfil › Desempenho included), with Android's own pieces: MapLibre maps on OpenStreetMap tiles, Media3 for videos, the upload as a Live Update, a home screen widget, shortcuts on the app icon and sharing to the app. Not yet: real-time push (needs Firebase keys), HDR, passkeys, and the photos kept on the phone (iOS's Perfil › Armazenamento).

## What stays the same

- The JSON API ([api/API.md](../../api/API.md)), the uploader, feeds, invites, notifications and saving originals, all in `:core` / `AlbumsKit`.
- The design rules in [AGENTS.md](../../AGENTS.md). Outside albums the app follows Apple Invites, and each album kind has its own look inside the album. All text is in pt-BR, and touch targets are at least 44.
- On Android, the full app is a new `:full` module next to `:lite`. On iOS, it's the `Albums` target (iOS 16 since 2026-12-19, when `AlbumsLite` was removed), with `ios/Shared/` (Repo, Uploader, Saver).

## 1. Look and motion

| | Lite today | Full app |
|---|---|---|
| Glass | Android: a translucent tint, with backdrops from a 24 px decode of the cover stretched out (no blur before Android 12). iOS: Liquid Glass only when available, plus a classic fallback. | Android: live blur (`RenderEffect`) and AGSL shaders for highlights. iOS: native Liquid Glass everywhere (`GlassEffectContainer`, buttons that merge and split, a tab bar that shrinks while scrolling). |
| Opening a photo | The viewer just appears. | The grid tile grows into the full-screen photo and shrinks back. Android: Compose shared elements with predictive back. iOS: `.navigationTransition(.zoom)`. |
| Scrolling | Plain, to stay cheap. | Parallax on the album cover, day tickets reacting to the scroll (`scrollTransition` on iOS), and smooth 120 Hz. |
| Fonts | System sans (`Type` is the one place to change). | Inter and Bricolage Grotesque. This could also go to Lite. |
| Album kinds | Only trips have their own look (blue, tactile buttons, stickers, boarding-pass days). | Every kind dresses its album, with little regard for Liquid Glass inside it. On iOS (`Albums/UI/Theme.swift`, `KindDecor.swift`): a trip is an island in the spirit of Animal Crossing: New Horizons (sea-green pages, cream paper cards with brown ink, sunny yellow, round letters, waves under the cover, photos with round corners); a wedding has a gold-leaf serif title, petals and a gold rule; a birthday has confetti, balloons and bunting; a day out has hills with the sun rising behind them; a night out has a neon title over a skyline with lit windows; Christmas has snow and a string of lights (its colors also in Lite). Nothing big is drawn over the middle of the cover: it's a photo of people. Android still has the earlier looks. |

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

## 4. The trip itinerary (Roteiro) [server]

Like curitiba-trip's Roteiro, but places are found, not typed in by hand. **Everything here is free:** no Google API and no paid map.

- **Where it lives:** a trip's glass bar becomes Fotos · Roteiro · Mapa. Roteiro shows the day's map on top and the day's stops below, with the day tickets to switch days.
- **Lugares:** a ticket before the days with every place of the trip (shared Google Maps links land here too). Places are the trip's, not a day's: those on no day yet come first, and each is put on days or taken off them from the list or from its page. A stop moves to another day ("Mudar de dia") in its place by time, keeping its "Fomos!".
- **The day's map:** the stay (green house), the stops numbered in order, the street route between them, and the way back dotted, as in curitiba-trip. On iOS, Apple's map (MapKit) with Apple's free routes between stops; on Android, free OpenStreetMap tiles (MapLibre with OpenFreeMap). The places come from OpenStreetMap, credited "© OpenStreetMap".
- **A stop:** time, place, how to get there (a pé, carro, Uber, ônibus) and a note. "Fomos!" counts for the whole group; only the owner marks it.
- **Adding a place, three ways:**
  1. **Search** OpenStreetMap through the API (Photon, as curitiba-trip's `/api/places`), ranked near the trip.
  2. **A Google Maps link:** pasted, or shared from Google Maps (Compartilhar › Albums, the share target in §6). The API follows the short link and reads the name and coordinates from the full URL; the address comes from Photon's reverse geocoding. Test with many kinds of links first (some carry only a place code: then search the name that came with it), and check that Google's cookie consent page doesn't answer instead when the server is in Europe.
  3. **Mark on the map:** drag a pin and name it, for what OpenStreetMap doesn't have.
- **What is saved:** name, category (comer, passeio, outro), address, lat/lng, the Google link if there was one, hours when OpenStreetMap has them, and a note. It's our data, kept as long as the album.
- **Photos of a place:** the album's photos taken within ~150 m of it show up by themselves (originals keep their GPS), and anyone can add photos by hand from the gallery.
- **Google's photos, hours and reviews:** only through "Ver no Google Maps" (opens the place in the Google Maps app) and "Rota no Google Maps" (the day's stops as waypoints). Links are free; the Places API is not (about US$ 0.05 per place opened with photos and reviews, checked 2026-12-01), and its terms forbid keeping that content or showing it on a non-Google map.
- **Stays (Hospedagem):** casa, hotel or Airbnb, with an address (searched, pasted from a link or marked on the map), check-in and check-out days, and who sleeps there. Each person's day starts and ends at their own stay, as in curitiba-trip.
- **Who edits:** only the album's owner (the host) adds and changes places, stops and stays, and marks "Fomos!" (decided 2026-12-01). Everyone else sees the Roteiro and can add photos to a place.
- **Photon:** the public server asks for fair use, which a few groups fit. If the app grows, run Photon on our own server (also free).
- **Server:** tables for places, stays (and who sleeps where), days and stops, all tied to the album; endpoints for search, reading a Google link, and the route between stops (OpenStreetMap routing, or straight lines when it doesn't answer).

## 5. Uploads and background work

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

## 6. The system around the app

- **Widgets:** "the photo of the day from the trip" and "Dia 6 de 12" (Glance on Android, interactive WidgetKit on iOS).
- **Share into an album:** from the gallery or the camera through the system share sheet (a Share Extension on iOS, a share target on Android). It also takes Google Maps links into the Roteiro (§4).
- **Shortcuts and Siri:** App Intents such as "Adicionar fotos à viagem de Floripa", and albums in system search.
- **Passkeys [accounts]:** sign in with a passkey besides the email code (Credential Manager on Android, AuthenticationServices on iOS). This could also go to Lite.

## 7. Large screens

- **Android:** apps targeting API 36 can no longer lock orientation or size on tablets and foldables. The full app needs adaptive layouts: grid and photo side by side, or album list and album.
- **iOS:** the same applies to iPad and to iOS 26's resizable windows.

## 8. Code

- **iOS 26:**
  - `@Observable` instead of `ObservableObject`, so fewer views redraw.
  - SwiftData for an offline copy of feeds.
  - `#Preview` for faster screen work.
- **Android 16:** current APIs with no `SDK_INT` checks, in the `:full` module, reusing `:core`.

## 9. Maybe later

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
8. **The Roteiro** (§4), with the trip map, widgets, and sharing into an album.
9. **Passkeys** (accounts) and **AI.**

**Not tied to the OS version, so these could also reach Lite:**
- the fonts;
- push;
- the other album kinds' looks;
- the trip map and the Roteiro;
- passkeys.

Lite keeps its fixed grid.
