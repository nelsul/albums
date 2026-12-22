# Android

One Gradle project, two modules: one app, **Albums**, for Android 11 and later. There was an Albums Lite too (Android 11, the full app being Android 16 only) until 2026-12-19, when the full app took Android 11 and Lite was removed, as on iOS.

| Module | What |
|---|---|
| `:core` | Everything under the screens: the API client (`Api`, `Accounts`, the Roteiro in `Roteiro.kt`), the session in the Android Keystore (`TokenStore`), the models of `api/API.md`, trip dates (`Trips`), the uploader (`upload/`: WorkManager, multipart straight to the bucket, the original file with its GPS), and the app layer (`Repo`, `HomeFeed`, `Saver`, like iOS's `Shared/`) |
| `:full` | **Albums**, Android 11+ (minSdk 30), `com.nelsul.albums`, designed for 4.7" 720p phones (360×640 dp) first: 1:1 with the iOS app. Jetpack Compose, Navigation Compose, Coil 3, Media3 (videos in the app) and MapLibre (maps) |

## The look

- **The app** (welcome, home, anything outside an album) follows Apple Invites: photos first, glass panels, white pills (`ui/Theme.kt` `AppColors`, `ui/Components.kt`).
- **Inside an album, its kind's look** (`AlbumPalette` and `KindDecor.kt`, the same as the iOS apps): a palette per kind, what the cover wears (confetti and balloons, snow, petals), a themed edge where the cover meets the page (waves, hills with the sun, a skyline, bunting, a string of lights, a gold rule), the dates and people as each kind's own tags, and each card's frame in the album list. A **trip** is an island in the spirit of Animal Crossing: New Horizons: sea-green pages, cream paper day tickets with brown ink, sunny yellow, heavy letters. **Christmas** ("Natal"): a pine-green night, Christmas red for the main button, gold for picks and words to tap (red is too dark to read as small text). Everything is drawn once on a canvas, never animated.
- Glass is a translucent tint. Backdrops are the cover blurred live where Android can (12+, with the visual effects on), else a 24 px decode of it stretched out (`Backdrop`, `liveBlur()`).

## Build

```bash
export JAVA_HOME="/Applications/Android Studio.app/Contents/jbr/Contents/Home"
cp local.properties.example local.properties   # then set sdk.dir
./gradlew :core:testDebugUnitTest :full:assembleDebug   # what CI runs
./gradlew :full:assembleRelease                         # minified, points to production (arm64, 32-bit ARM, x86_64)
./gradlew :full:lintDebug                               # no NewApi: nothing calls what Android 11 doesn't have
```

Release builds are signed with the real key when `android/keystore.properties` exists (git-ignored, only on Nelson's Mac: `storeFile`, `storePassword`, `keyAlias`, `keyPassword`), else with this machine's debug key. A debug-key build installs fine for testing, but a phone has to uninstall it before installing one signed with the real key.

**A new version reaches people as an APK, not through a store**, so the app says when there is one: at the top of the home screen, "Tem versão nova do Albums" with "Baixar" (`UpdateCard` in `HomeScreen.kt`, `Repo.checkUpdate`, `GET /api/app/release`), which hands the APK's address to the browser; opened, it installs over the one there (the same signing key, or Android refuses it). "Depois" hides it until the app opens again. **To release:** raise `versionCode` and `versionName`, build `:full:assembleRelease`, put the APK in the bucket (below), then set `android` in `api/release.json` to that version, build and address (`https://albums.nelsul.com/api/app/android/Albums-<version>-android.apk`, which sends the browser to the file in the bucket), and merge (it deploys). To see the notice on the local stack, start the API with a higher build in `APP_RELEASE` (api/API.md).

The APK goes into the bucket from the server, which has the bucket's keys (the Mac doesn't): copy it there and run the API's `put-app` in the deployed app's container, as the Viagem import ran.

```bash
V=0.2.3   # the version built
cp full/build/outputs/apk/release/full-release.apk /tmp/Albums-$V-android.apk
scp /tmp/Albums-$V-android.apk <server>:/tmp/
ssh <server> "cd ~/apps/albums && docker compose run --rm --no-deps -v /tmp/Albums-$V-android.apk:/tmp/Albums-$V-android.apk:ro app /app/albums put-app /tmp/Albums-$V-android.apk && rm /tmp/Albums-$V-android.apk"
curl -sIL https://albums.nelsul.com/api/app/android/Albums-$V-android.apk | grep -i -E '^HTTP|content-length'   # 302, then 200 and its size
```

Locally the same command is `./dev.sh put-app /absolute/path/Albums-$V-android.apk`.

## Against the local stack

With the API (`./dev.sh`, port 8096), the account service (8092) and SeaweedFS (8336) running on the Mac (see AGENTS.md), set in `local.properties`:

```
apiBaseUrl=http://127.0.0.1:8096
accountsBaseUrl=http://127.0.0.1:8092
```

and forward the ports to the emulator or a phone on USB:

```bash
adb reverse tcp:8096 tcp:8096 && adb reverse tcp:8092 tcp:8092 && adb reverse tcp:8336 tcp:8336
```

Debug builds allow plain HTTP to 127.0.0.1 only (`src/debug`). Log in with a test person's email (`gabi@example.test`): the code is printed in the account service's output. Or skip the login with a fixed session:

```bash
adb shell am start -n com.nelsul.albums.debug/com.nelsul.albums.full.MainActivity --es devToken tok-ana
```

To see the app as on a 4.7" phone: `adb shell wm size 720x1280 && adb shell wm density 320` (`wm size reset` / `wm density reset` to undo).

## Things that matter

- **Originals keep their GPS** only when read through MediaStore with `ACCESS_MEDIA_LOCATION` and `setRequireOriginal` (`upload/PickedMedia.kt`); the photo picker's own copies drop the location. The app asks for gallery access before opening the picker; if refused, it uploads the picker's copy.
- **EXIF times are local times.** `exifMoment` uses `OffsetTimeOriginal` when present, else the phone's time zone, never UTC.
- **Photo URLs are signed once a day**: Coil's caches are keyed by the URL without its query (`mediaKey`).
- **Photos load like Apple Photos** (`ProgressiveImage`): the ~1 KB placeholder from the API at once, then the 480 px thumbnail (grid) or the 1600 px display version (full screen) on top. Files still on this phone show from the local picture with their progress (`LocalTile`, `LocalThumbs`) until the server's versions are ready; the album polls every few seconds while anything is pending.
- **The uploader sends a ~480 px preview first** (`PUT /api/media/{id}/preview`), so the others see the photo before the original arrives. `LocalThumbs` makes it with `ImageDecoder` (applies the EXIF rotation; the system thumbnailer sometimes doesn't) and asks the thumbnailer for videos with the plain MediaStore URI (it refuses `requireOriginal` ones). The emulator can't decode iPhone HDR HEVC frames: local video tiles show a stand-in there.
- **New accounts:** the account service creates them with just the email, so after the first login (and on launch, if unfinished) the app shows "Crie seu perfil" (`NewProfileScreen`): a photo, a name and an @ suggested from the name. The @ is computed until edited, so the two fields never feed each other.
- **Profile photos** go through `rememberAvatarPicker`: the photo picker, a decode at 2048 px at most, the circle framer (`AvatarCrop.kt`), then a 512 px JPEG. The cut runs on the screen's scope, since the framer leaves the screen as soon as "Usar foto" is tapped.
- **Profiles and friends belong to the account service** (`core/People.kt`), shared by every nelsul.com app. The app talks to it directly with the same bearer session, then calls `POST /api/me/sync` so Albums' copy of my name, @ and photo updates at once. Its people have account ids, not Albums ids: the person card (`feature/people/PersonSheet.kt`) looks people up by @. Avatars pick their pastel from the name, so the same person looks the same in both.
- **Likes show at once** (`PhotoScreen.toggleLike`): the feed is patched in place (`Repo.patch`), the request goes behind, and the like goes back if it fails. Double-tapping a photo likes it. Comments and likes lists are sheets in the album's colors (`feature/album/Reactions.kt`).
- **Notifications** (`feature/notifications`, `core/NotificationCheck.kt`): the list comes from `GET /api/notifications`, and the bell on the home screen shows the unread count. There is no push yet (that needs FCM keys): a periodic WorkManager job looks every ~15 minutes and posts what's new as system notifications (channel "activity"), remembering the newest one shown. Debug builds run it at once with `--ez checkNow true`; `--es open notifications` opens the list.
- **Getting into an album takes two people:** the owner invites friends ("Convidar amigos" in `MembersScreen`, `InviteFriends.kt`) and they accept on the home screen; someone with the code asks, and the owner approves in the album's people. Until then the home screen shows only the album's cover, name and owner (`WaitingCard`, from `GET /api/albums/waiting`).
- **Saving originals to the gallery** (HEIC and video as sent) into `DCIM/Albums`, with no storage permission: one from the photo screen, or several picked in the album grid ("Selecionar") (`Saver.kt`). It asks first (`SaveChoice`, words from `Saver.ask`, the same as iOS): **with the original date** goes through the system's download manager; **as new** goes through `SaveWorker`, which downloads into a pending MediaStore entry and writes today's date over the dates inside the file before the gallery scans it (`FreshDates`: EXIF dates and offsets, HEIC through the EXIF block `MediaMetadataRetriever` points to since ExifInterface's ranges are wrong there, and MP4/MOV `mvhd`/`tkhd`/`mdhd` and iPhone's `creationdate`). Apps can't set `DATE_TAKEN`, and Google Photos reads the file, so the date has to change in it; only those bytes change. A batch goes oldest first, so the newest ends on top.
- **Album covers:** the owner picks one of the album's photos ("Usar como capa", or "Escolher uma foto do álbum"), sends a separate photo (the same framer at 4:3, up to 1600 px), or goes back to automatic (the newest photo). `coverOf` shows the chosen cover, else the newest photo.
- **Albums of every kind** (`feature/create/AlbumForm.kt`): the same screen creates one (the kind first, then name, dates and place, all but the name optional) and lets the owner edit it (the pencil on the album's cover), kind included. Each kind in its own colors.
- **Cancelling an upload:** the × on a row of the uploads screen, after a question, for files still on their way or failed (`Uploads.cancel`, which also drops it on the server).
- **An upload belongs to who picked it** (`UploadJob.session`, a hash of the session, and `owner`). Signing out stops and forgets every upload; after an expired session, the same person's go on in the new one and anyone else's are dropped (`Uploads.claim`). The worker asks before each request, so one person's photo is never sent as another's.
- **Shared files** are copied into `files/inbox`, each in a folder of its own with its own name (`Inbox`), and the copy goes once no upload needs it (a video's as soon as it's sent). The album picked waits for the whole copy ("Preparando…").
- Uploads survive the app being closed: the queue is saved in `files/uploads.json` (on a background thread, a burst of changes in one write) and each file is one unique WorkManager job. A pick counts as a batch ("Enviando 2 de 3"); finished rows go once the album has the photo ready.
- **Launch and albums are quick:** the home screen comes from the last time (`noBackupFilesDir/home.json`) while the network answers; covers come with each album (`auto_cover_url`). An album's feed loads in pages of 500 (100 on older servers), shown once; back within a minute, nothing is asked again, later only the first page, merged off the main thread. A screen that leaves cancels its requests.
- The session and the queue are excluded from backups (`data_extraction_rules.xml`).

## The app (`:full`)

Its screens (`full/src/main/java/com/nelsul/albums/full`) mirror `ios/Albums/`:

- **Android 11 is the floor.** What newer systems have is used where it's there, with what older ones show instead: the live blur (Android 12), the upload's Live Update (Android 16; before it an ongoing notification with a progress bar), the system's widget corners (12), the notification and photo permissions (13). `./gradlew :full:lintDebug` shows no `NewApi`. Only an Android 16 emulator exists on Nelson's Mac, so older systems are checked by lint, not by running.
- **Light on a small phone: `Tuning.kt`, Perfil › Desempenho** (the same screen as iOS). A phone with less than 4.5 GB of memory starts on "Leve"; the others on "Completo". Each piece can be changed: **Qualidade das fotos** (the pixels a full-screen photo is decoded at: 1000, 1600 or the screen's; the feed's: 750, 1100, 1400), **Fotos na memória** (10%, 18% or 25% of the app's memory for decoded pictures, and 6, 10 or 16 downloads at a time), **Efeitos visuais** (the live blur and the cover's parallax), **Vídeos começam sozinhos** (off, a video is fetched and played only on a tap) and **Mapas** (off, no map anywhere: the Roteiro is the day's list).
- **Photos kept on the phone** (`core/KeptPhotos.kt`, `full/KeptInterceptor.kt`, Perfil › Armazenamento), the same as iOS: what the app downloads to show (a tile's thumbnail, a photo's full-screen version; of a video, only the thumbnail) stays for good in the albums that keep their photos, in `noBackupFilesDir/Kept/<album>/`, outside the backups. The picture loader looks there first (a Coil interceptor reads the kept file: no request, no cache) and moves in what it downloads, so a picture is on disk once; everything else goes to the 600 MB cache as before. The album's list of photos is kept with them (`feed`, gzipped), so an album opens at once and without the network. On by default, album by album in Armazenamento, which also shows how much each album takes and removes it. A photo deleted, an album left, an album turned off and signing out remove what was kept.
- **Changing an album's kind keeps everything, and the owner deletes an album** (`feature/create/AlbumForm.kt`, `EraseAlbumDialog` in `ui/Components.kt`, `Repo.eraseAlbum`), as on iOS: the kind picker also shows when editing (a trip's Roteiro and dates stay on the server and are back when it's a trip again), and "Apagar álbum" is in the album's menu, at the end of the form and in its people. Only a trip is seen one day at a time.
- **The pinch moves only the photos** (`Gallery.kt`, `SlotInfo.still`): with the cover, the days or the title on screen, those items undo the grid layer's scale, are drawn above the photos on the page's color, and both grids keep the same scroll position. Their first row is then the same photos in the same place, so the two grids grow out of that row (the anchor is the first tile, not the one under the fingers); with the header off screen the zoom stays around the photo under the fingers.
- **The home is a feed** (`feature/home/HomeScreen.kt`, `FeedPost.kt`, `core/HomeFeed.kt`), as on iOS: the albums in a row of cards in their kinds' frames (the one happening now first), then the photos and videos of every album, newest moment first (`GET /api/feed`, 30 at a time, more as the end comes near), each in its album kind's frame wearing the album's tag. The picture opens the photo in its album, the tag opens the album, the heart likes in place. The last first page is kept on disk, so the app opens on photos.
- **Look:** Inter and Bricolage Grotesque (`res/font`, SIL OFL, `full/licenses/`); the app outside albums is Apple Invites with the featured cover blurred live behind the home screen; inside an album, the kind's palette (`ui/Theme.kt` `paletteOf`): trips in blue, weddings in paper and gold with a serif title, birthdays with confetti, days out in green, nights out in neon with a glowing title, Christmas in pine green, red and gold with snow on the cover (`Snow` in `feature/album/AlbumParts.kt`, also on its card in the new-album form, next to the birthday's confetti).
- **Tabs:** Início, Atividade and Amigos in a floating glass bar (`AlbumsApp.kt`).
- **The album** (`feature/album`): the cover with parallax, the trip's days as tickets with their dates (HOJE 01/12), and the gallery at 1, 3, 5, 7, 9 per row: pinch, or the grid button (`Gallery.kt`; the level is remembered). Like Apple Photos, a pinch crossfades between two grids (`ZoomGrid`): the level being left fades out while the next one, already scrolled so the photo under the fingers lands where the zoom carries it, grows in under it; a long pinch goes on through the levels. Levels share decode sizes (1 per row at the screen's width, 3 and 5 at the 3-per-row size, 7 and 9 at the 9-per-row size); at 1 per row a near-square photo shows its 3-per-row tile until the full width is ready, and where scrolling stops at 3 or 5 per row the full-width versions on screen go to disk ahead on Wi-Fi. Holding a tile opens its menu (save, map, select, delete); selecting has "Todas" and a sideways drag. The menu: select to save, uploads, people, invite, and for the owner edit (title, place, dates, a new invite code), the cover from a photo, a new photo or automatic. Trips also have **Roteiro** and **Mapa** in a bar at the bottom.
- **Dates say their year once it isn't this one** (`formatMoment`, `Media.whenText`: "Sáb, 21 out 2023 · 20:10"; an album's tag through `Trips.dated`), since the home feed runs across years. A photo whose file had no date and that was added after its album's days stands at the album's first day (the server's guess, `taken_guessed` in api/API.md) and shows that day without an hour.
- **Photos and videos** (`PhotoScreen.kt`): full screen like Reels (swipe up), grown out of their tile with a shared-element transition. Videos play in the app (Media3) with sound and controls. A pinch zooms the photo or the video 1 to 5 times (`PageZoom`, `zoomGestures`) and, zoomed, a finger moves it as far as the picture goes; at its size a swipe changes photos, zoomed every drag is the picture's, as on iOS. Zooming hides the buttons, decodes the photo at 1600 px at least, and the page is back at its size once off screen. The video is drawn on a `TextureView`, so it zooms with its page. "Ver no mapa" for items with GPS.
- **Maps** (`feature/map/Maps.kt`): MapLibre with OpenFreeMap's tiles from OpenStreetMap (free, no key). The album's photos as round pins that group when close; the Roteiro's day with the stay, numbered stops with their pictures and the way between them dotted.
- **Roteiro** (`feature/roteiro`): one day at a time, with "Lugares" before the days: every place of the trip (those on no day yet first), each put on days or taken off them there or in its sheet. A stop moves to another day by its time, keeping its "Fomos!". "Fomos!", reordering, places found in OpenStreetMap or from a Google Maps link on the clipboard, the place's pictures and the album's photos taken there, "Como chegar" in Google Maps, and where we sleep (stays, nights, who's in each). Only the owner changes it.
- **System** (`system/`):
  - uploads show as a **Live Update** on Android 16 (`LiveUpload.kt`: a promoted ongoing notification with ProgressStyle, on the lock screen and as a status bar chip), the Android side of the iOS Live Activity;
  - the **trip widget** (`TripWidget.kt`): "Dia 3 de 8", or "Faltam 12 dias", over the cover;
  - **shortcuts** on the app icon (`Shortcuts.kt`): the newest albums and "Enviar fotos" to the trip happening now;
  - **sharing to Albums** (`ShareActivity.kt`): photos and videos from any app go to the album picked (copied into the app first, since the share only lends them); a Google Maps link becomes a place in a trip's Roteiro;
  - a tap on a notification opens its photo, or its album.
- **Notifications** are still the 15-minute background check of `:core` (`NotificationCheck`): real-time push needs Firebase (FCM) keys from Nelson's Firebase project, and the API pushes only to iOS for now.
