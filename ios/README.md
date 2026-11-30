# iOS: Albums Lite

The iOS Albums Lite: SwiftUI, **iOS 16 and later**, made to run well on an iPhone 8. It's 1:1 with the Android Lite ([android/](../android/)) on the same API ([api/API.md](../api/API.md)). Why it's built this way: [docs/research/ios-ai-workflow.md](../docs/research/ios-ai-workflow.md).

| Folder | What |
|---|---|
| `AlbumsKit/` | Swift package with everything that isn't UI: the API's shapes, the HTTP clients (Albums and the account service), the session in the Keychain, trip dates and labels. `swift test`, no simulator |
| `AlbumsLite/` | The app: `App/` (entry, `Repo`, navigation), `UI/` (theme and components), `Features/` (screens) |
| `AlbumsLiteTests/` | App tests (Swift Testing) |
| `project.yml` | The Xcode project, for XcodeGen. The `.xcodeproj` is generated and not in git |
| `Config/` | On the simulator, `Debug` points at the local stack; on a real iPhone (Debug or Release), at production. `Local.xcconfig` (git-ignored) holds `DEVELOPMENT_TEAM` |

## Build and run

```bash
brew install xcodegen          # once
cd ios && xcodegen generate     # after pulling or changing project.yml
(cd AlbumsKit && swift test)
xcodebuild -project AlbumsLite.xcodeproj -scheme AlbumsLite -destination 'generic/platform=iOS Simulator' build
```

To try it against the local stack (root [AGENTS.md](../AGENTS.md)), use the 4.7" simulator: an iPhone SE (3rd generation) on iOS 26.4, the oldest iOS that Xcode 27 still downloads. In Debug, `-devToken tok-ana` signs in as a test person:

```bash
xcrun simctl launch --terminate-running-process <udid> com.nelsul.albums.lite -devToken tok-ana
```

`-classicGlass YES` shows the iOS 16–25 look (material blur instead of Liquid Glass) on a newer simulator.

## Things that matter

- **iOS 16 is the floor.** There's no `@Observable` (state is `ObservableObject`), no `#Preview` and no SwiftData, and anything newer goes behind `if #available`. The compiler enforces this, so a green `xcodebuild build` means it builds for iOS 16. Running on iOS 16 needs a real iPhone through **TestFlight**: Xcode 27 can't install on iOS 16 phones or run iOS 16 simulators.
- **Glass:** `.glass(shape)` is Liquid Glass on iOS 26+ and a material blur before that. Liquid Glass doesn't follow rotation or scale, so a tilted card uses a plain tint.
- **For an iPhone 8 (A11, 2 GB):**
  - images are decoded at the size they're shown (`RemoteImage(pixelSize:)`), and the full screen uses the 1600 px display version, never the original;
  - placeholders and backdrops enlarge 24 px pictures instead of blurring live (`.blur` on grid tiles costs every scrolled frame);
  - grids are lazy.
- **Uploads** (`App/Uploader.swift`):
  - The photo picker hands over copies in their original encoding (HEIC, MOV), with their EXIF and GPS ("Location is included"), so no photo library permission is asked.
  - Each original is cut into the API's 16 MiB parts, one file each, and sent by a background `URLSession`. iOS keeps sending with the app suspended or closed. "Complete" goes the same way, and `AppDelegate` hands iOS's wake-ups to the uploader.
  - A ~480 px JPEG goes first as the album's preview.
  - The queue is saved in `Application Support/Uploads/jobs.json` and picked up again on launch.
  - "Só no Wi-Fi" asks iOS to hold the parts until there's Wi-Fi.
  - Progress redraws at most 4 times a second.
- **Images** go through Nuke, cached on disk by their path without the query, because signed URLs change daily (`mediaKey`).
- **Layout:** photos fill as `overlay`s on a base that takes the given size, so a `.fill` image never widens the screen.
- **The session token** lives only in the Keychain (`TokenStore`, this device only). Never log it.

## Status

Done:
- login (email and code);
- albums (featured, grid, filters, joining with a code, new trip);
- the album (hero, day tickets, grid, local tiles with progress while sending, refresh while processing);
- sending photos and videos in the background (uploads screen, retry, cancel, "Só no Wi-Fi");
- photos and videos full screen, with captions, likes (double tap too), comments and who liked;
- deleting.

Next, to match Android: profile, friends, the person card and album members.
