# iOS: Albums

One app: **Albums** (`Albums/`, scheme `Albums`, `com.nelsul.albums`), SwiftUI, **iOS 16 and later**: it runs from an iPhone 8 to the newest iPhone, with what newer systems offer where they have it (Liquid Glass on iOS 26). It's on the same API as the Android apps ([api/API.md](../api/API.md)); its plan is [docs/research/albums-full.md](../docs/research/albums-full.md). There was an Albums Lite for iOS too (iOS 16, the full app being iOS 26 only) until 2026-12-19, when the full app took iOS 16 and Lite was removed. Why iOS is built this way: [docs/research/ios-ai-workflow.md](../docs/research/ios-ai-workflow.md).

| Folder | What |
|---|---|
| `AlbumsKit/` | Swift package with everything that isn't UI: the API's shapes, the HTTP clients (Albums and the account service), the session in the Keychain, trip dates and labels. `swift test`, no simulator |
| `Shared/` | The app's layer under the screens: `Repo`, `Uploader` (background uploads, `PickedFile`, `AppDelegate`), `Saver`, `Push` |
| `Albums/` | The app: `App/`, `UI/` (theme, images, `Compat`, `MapCanvas`, `Pager`, `Zoomable`), `Features/`. `Resources/Welcome/` holds the welcome cards' photos (real people): git-ignored, only on Nelson's Mac; without it the cards show gradients |
| `AlbumsTests/` | App tests (Swift Testing) |
| `project.yml` | The Xcode project, for XcodeGen. The `.xcodeproj` is generated and not in git |
| `Config/` | On the simulator, `Debug` points at the local stack; on a real iPhone (Debug or Release), at production. `Local.xcconfig` (git-ignored) holds `DEVELOPMENT_TEAM` |

## Build and run

```bash
brew install xcodegen          # once
cd ios && xcodegen generate     # after pulling or changing project.yml
(cd AlbumsKit && swift test)
xcodebuild -project Albums.xcodeproj -scheme Albums -destination 'generic/platform=iOS Simulator' build
```

To try it against the local stack (root [AGENTS.md](../AGENTS.md)), use the 4.7" simulator: an iPhone SE (3rd generation) on iOS 26.4, the oldest iOS that Xcode 27 still downloads. In Debug, `-devToken tok-ana` signs in as a test person:

```bash
xcrun simctl launch --terminate-running-process <udid> com.nelsul.albums -devToken tok-ana
```

`-legacy YES` takes the iOS 16 paths on a newer simulator: the classic glass (a material blur, or a plain tint with the effects off) and the usual push in place of the zoom transition. `-tuning.quality low` (or `medium`, `high`) and `-tuning.memory low` start the app with those choices of Perfil › Desempenho.

## Things that matter

- **iOS 16 is the floor.** There's no `@Observable` (state is `ObservableObject`), no `#Preview` and no SwiftData. The compiler enforces this, so a green `xcodebuild build` means it builds for iOS 16. Running on iOS 16 needs a real iPhone through **TestFlight**: Xcode 27 can't install on iOS 16 phones or run iOS 16 simulators. Until then the iOS 16 paths are looked at with `-legacy YES`.
- **What only newer systems have is in `UI/Compat.swift`**, each with what older ones show instead; screens call those and never write `if #available`:
  - `.glass(in:)` and `GlassGroup`: Liquid Glass on iOS 26; before it a material blur, or a plain dark tint with the effects off;
  - `.zoomSource` / `.zoomed`: the photo growing out of its tile (iOS 18), else the usual push;
  - `.changed(of:)` (iOS 16's `onChange`, which every system has), `.destination(item:)`, `.bounce(on:)`, `NothingHere`, `.shrinkingTabBar()`.
  - The tab bar is `TabView` with `tabItem` (the `Tab` type is iOS 18); the system draws it in Liquid Glass where it has it.
- **Maps are `MapCanvas`** (`UI/MapCanvas.swift`): MapKit's own `MKMapView` with the app's pins (any SwiftUI drawing, `MapPin`) and lines (`MapLine`), the same on every system. SwiftUI's `Map` draws content only from iOS 17. It's used by the photo map, the Roteiro, "Marcar no mapa" and "Ver no mapa". A pin's name is written only where it covers no other pin or name.
- **The photo screen's pages:** `Pager` (`UI/Pager.swift`) on every iOS, a paging collection view with SwiftUI pages, only the page on screen and the one arriving alive. (SwiftUI's own paging scroll view is iOS 17, and its lazy pages opened on the wrong photo once a page was a scroll view of its own and something read the screen's accessibility.)
- **A photo or a video zooms with a pinch** (`UI/Zoomable.swift`, 1 to 5 times) and, zoomed, moves under a finger as far as the picture goes, not into the black around it. A UIKit scroll view with the SwiftUI page inside: at its size it doesn't scroll, so a swipe changes photos; zoomed, every drag is the picture's (pinch back to change photos). Zooming hides the buttons (a tap brings them back), decodes the photo at 1600 px at least, and the page is back at its size when it leaves the screen. A video keeps playing.
- **The video player** is an `ObservableObject` (`VideoModel`), with its clock apart (`VideoClock`): only the controls are drawn again 10 times a second, never the page.
- **Light on an iPhone 8 (A11, 2 GB): `App/Tuning.swift`, Perfil › Desempenho.** An iPhone with less than 3.5 GB starts on "Leve"; the others on "Completo". The person changes each piece:
  - **Qualidade das fotos:** how many pixels a full-screen photo is decoded at (1000, 1600 or the screen's), and the feed's photos (750, 1100, 1400);
  - **Fotos na memória:** the decoded pictures kept in memory (48, 128 or 320 MB), how many download at once (6, 10, 16) and how many are fetched ahead full screen;
  - **Efeitos visuais:** the live blur behind glass (before iOS 26), the cover moving with the scroll, the map's 3D relief;
  - **Vídeos começam sozinhos:** off, a video is fetched and played only on a tap;
  - **Mapas:** off, the app shows no map (the Roteiro is the day's list).
  - Always: images are decoded at the size they're shown (`RemoteImage(pixelSize:)`), never the original; placeholders and backdrops enlarge tiny pictures instead of blurring live; grids are lazy; the kinds' decorations are drawn once on a `Canvas`, not animated.
- **Uploads** (`Shared/Uploader.swift`):
  - The photo picker hands over copies in their original encoding (HEIC, MOV), with their EXIF and GPS ("Location is included"), so no photo library permission is asked.
  - Each original is cut into the API's 16 MiB parts, one file each, and sent by a background `URLSession`. iOS keeps sending with the app suspended or closed, and `AppDelegate` hands iOS's wake-ups to the uploader.
  - **Everything picked is handed to iOS at once** (three files prepared at a time; big videos wait while 1 GB of parts is already cut). Only what's queued in the session travels with the app closed: what the app queues when iOS wakes it in the background waits for the system's good moment, which can be the next time the app opens. iOS's half minute after the person leaves is asked for, to finish handing over.
  - **No connection is not an error.** Starting a file, asking for its links and "complete" wait and try again by themselves: in a moment (2 s up to a minute), when the connection is back (`NWPathMonitor`), when the app is. The album says "Sem conexão" meanwhile. A file fails only when the server says no or the phone has no room; what failed for the connection (a part after 8 tries) is tried again when the app opens.
  - **"Complete" is asked directly while the app runs**, also in the seconds iOS gives it when the last part arrives with the app closed; without a connection it goes to the session. iOS wakes a closed app when *all* its transfers are done, so a batch sent with the app closed turns ready together, at the end.
  - A file stopped midway (the app closed while preparing, a part's file gone) goes on for the same upload on the server; when it has to start over, the old upload is taken back, so no preview stays in the album without arriving.
  - Force-quitting the app (swiping it away) makes iOS cancel its transfers: they start again when the app opens.
  - A ~480 px JPEG goes first as the album's preview (a video's first frame: AVFoundation reads it through a link with the file's extension, the stored original has none).
  - The queue is saved in `Application Support/Uploads/jobs.json` and picked up again on launch.
  - "Só no Wi-Fi" asks iOS to hold the parts until there's Wi-Fi.
  - Progress redraws at most 4 times a second.
- **Profile photos** go through `avatarPicker`: the photo picker, a decode at 2048 px at most (a 48 MP photo would not fit an iPhone 8), then `AvatarCropView` (pinch and drag in a circle) to a 512 px JPEG.
- **Notifications:** the list in the app (`ActivityView`, the Atividade tab) and push (`Shared/Push.swift`): offered once the person is in an album (`NotificationOffer`), a tap opens the album or the photo, and the icon's badge follows the unread count.
- **Album covers:** the owner picks one of the album's photos, sends a separate photo (`coverPicker`, the crop at 4:3 up to 1600 px), or goes back to automatic.
- **Images** go through Nuke, cached on disk by their path without the query, because signed URLs change daily (`mediaKey`).
- **Layout:** photos fill as `overlay`s on a base that takes the given size, so a `.fill` image never widens the screen.
- **The session token** lives only in the Keychain (`TokenStore`, this device only). Never log it.

## Extensions and capabilities

The `Albums` target ships two extensions, built and embedded with it:

| Target | What |
|---|---|
| `AlbumsWidgets/` (`com.nelsul.albums.widgets`) | The upload Live Activity (lock screen and Dynamic Island) and the trip widget ("Dia N de M" over the cover). `AlbumsWidgets/Shared/` is compiled into the app too: the Activity's shape, the widget's snapshot and the share inbox |
| `AlbumsShare/` (`com.nelsul.albums.share`) | "Compartilhar" from Photos, Safari or Google Maps: photos, videos and links wait in the inbox until the app opens, then go to the album picked (a Maps link becomes a place in a trip's Roteiro) |

In the app: push (`Shared/Push.swift`, the offer in `App/NotificationOffer.swift`), the Live Activity (iOS 16.2; the widget extension's floor) and widget sync (`App/LiveUpload.swift`), `BGContinuedProcessingTask` while picked photos are prepared (iOS 26, `App/Background.swift`), Siri and Shortcuts (`App/Intents.swift`: "Abrir álbum", "Enviar fotos para o álbum"), and iPad.

**The home is a feed** (`Features/HomeView.swift`, `Features/FeedPost.swift`, `App/HomeFeed.swift`): the albums in a row of cards in their kinds' frames (the one happening now first), then the photos and videos of every album, newest moment first (`GET /api/feed`, 30 at a time, more as the end comes near). Each post is the picture in its album kind's frame (`kindFrame`) wearing the album's tag (`KindTag`): the picture opens in its album, the tag opens the album, and likes work in place. Tall photos are cut to 4:5 and wide ones to 1.91:1. The last first page is kept in `Caches/home-feed.json`, so the app opens on photos without a connection; it's dropped at sign-out. **Dates say their year once it isn't this one** (`Labels.moment`, `Media.when`: "Sáb, 21 out 2023 · 20:10"; an album's tag through `Trips.dated`), since the feed runs across years. A photo whose file had no date and that was added after its album's days stands at the album's first day (the server's guess, `taken_guessed` in api/API.md) and shows that day without an hour.

**Photos kept on the iPhone** (`App/KeptPhotos.swift`, Perfil › Armazenamento): what the app downloads to show (a tile's thumbnail, a photo's full-screen version; of a video, only the thumbnail) stays for good in the albums that keep their photos, in Application Support, outside the backups. It's the picture pipeline's disk cache: a kept file is found first, the rest goes to the 600 MB cache as before. The album's list of photos is saved with them (packed, in the album's folder), so the album opens with it at once and without the network; the whole list is then asked for again. On by default, album by album in Armazenamento, where what's kept is counted and removed. A photo deleted from its album, an album the person left and signing out remove what was kept.

The capabilities are in `project.yml` (`entitlements:`, written to each target's `.entitlements` by XcodeGen); automatic signing turns them on for the App IDs:

- **Push Notifications** on `Albums`. The server pushes with an APNs key (.p8) from the developer account, saved as the secrets `APNS_KEY` (the .p8 file as is), `APNS_KEY_ID` and `APNS_TEAM_ID` in the repo's "production" environment; a deploy passes them to the API.
- **App Groups** `group.com.nelsul.albums` on `Albums`, `AlbumsWidgets` and `AlbumsShare`: the widget's data and the share inbox live there.

Without the APNs key everything else works and the app keeps the in-app list.

## TestFlight

The app is in App Store Connect ("Albums by Nelsul") and goes to friends through TestFlight's internal testing. ("Albums Lite by Nelsul" is still there from before 2026-12-19; no new builds go to it.) To send a new build, raise `CURRENT_PROJECT_VERSION` (each upload needs a new one), then archive and upload with automatic signing:

```bash
xcodebuild archive -project Albums.xcodeproj -scheme Albums -configuration Release -destination 'generic/platform=iOS' -archivePath build/Albums.xcarchive -allowProvisioningUpdates
xcodebuild -exportArchive -archivePath build/Albums.xcarchive -exportOptionsPlist Config/ExportOptions.plist -exportPath build/export -allowProvisioningUpdates
```

`Config/ExportOptions.plist` uploads straight to App Store Connect; the build shows up in TestFlight after Apple processes it (a few minutes).

**Then tell the apps:** once the build is in TestFlight, set `ios` in `api/release.json` to its version and build, and merge (it deploys). Every older build then shows, at the top of the home screen, "Tem versão nova do Albums" with "Abrir TestFlight" (`UpdateCard` in `Features/HomeView.swift`, `Repo.checkUpdate`, `GET /api/app/release`): TestFlight's own address first, the web one when the phone doesn't take it. "Depois" hides it until the app opens again. To see it on the local stack, start the API with a higher build in `APP_RELEASE` (api/API.md).

## Status

What Android Lite does, and more (below):
- login (email and code);
- **new accounts:** the account service creates an account with just the email, so the app asks for a photo (with the crop), a name and an @ (suggested from the name, checked as you type) before anything else (`NewProfileView`);
- albums (the home's row and feed, joining with a code), a new album of any kind (trip, wedding, birthday, days and nights out, Christmas, other), and the owner editing its kind, name, dates and place (`NewAlbumView`, `EditAlbumView`);
- **Changing an album's kind keeps everything** (`EditAlbumView`, the `KindPicker` of `NewAlbumView`): a trip turned into a night out keeps its Roteiro, places and stays on the server, and its dates (a kind with one day keeps the trip's return unless the day is changed); they're back when it's a trip again. The header redraws for the new kind at once (its `headerKey` has the kind), and only a trip is seen one day at a time;
- **Deleting an album** (`eraseAlbum`, `eraseAlbumDialog` in `AlbumView.swift`): the owner's "Apagar álbum" in the album's menu, at the end of "Editar álbum" and in its people, after a question that says what goes and for how many people. It drops the album's uploads under way, its photos in the feed and what was kept of it on the iPhone;
- **The pinch moves only the photos** (`GalleryGrid`, `headerCover`): with the header on screen, a picture of it stands still over both layers of the level change, the snapshot is masked below it, and the grid keeps its scroll position. Its first row is then the same photos in the same place at both levels, so the two layers grow out of that row (the anchor is the first photo, not the one under the fingers, which is rows away at the other level: around it the layers flew apart). With the header off screen the zoom stays around the photo under the fingers;
- **Christmas** ("Natal", `AlbumKind.christmas`; Games Night's Amigo oculto albums are this kind): its own palette inside the album (pine green, red main button, gold picks, cream text: `Palette.of(.christmas)`, the same colors as Android) and a stand-in cover from pine to red with a thin gold ribbon, with `Snow` over the cover, like a birthday's `Confetti`. An app older than this shows these albums as Other; edits send the kinds the app knows (`X-Albums-Kinds`), so the API keeps a Christmas album's kind when an older app sends Other back (api/API.md);
- the album (hero, day tickets, the whole album loaded, local tiles while sending);
- sending photos and videos in the background, and cancelling one (the × on its row, or holding it);
- photos and videos full screen, with captions, likes, comments and who liked;
- profile (photo with the circle crop, name, @, friends, sign out), friends (requests, search by @, share my @), the person card from any avatar or name, and album members (remove, leave, invite);
- notifications (in the app) and the album cover chosen by the owner;
- invites that friends accept, and joining by code with the owner's approval (`InviteFriendsSheet`, `WaitingCard`).
- saving originals to Photos (HEIC and video as sent, add-only access): one from the photo screen, or several picked in the album grid ("Selecionar") (`Shared/Saver.swift`). It asks first (`.saveChoice`, words in `AlbumsKit/SaveQuestion.swift`, the same as Android): **as new** (the asset's `creationDate` is now, so it's on top of Photos; a batch goes oldest first so the newest ends on top) or **with the original date** (`taken_at`, else what Photos reads from the file).
