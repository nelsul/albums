# Albums

Shared photo and video albums for events: trips, weddings, birthdays, and days and nights out with friends. Everyone at the event adds their photos and videos in full quality, and the album has its own look for each kind of event.

There are two native apps, each on Android and iOS:

| | Android | iOS |
|---|---|---|
| **Albums Lite**: made to work well on small, simple phones | Android 11+, designed for 4.7" 720p | iOS 16+, runs well on an iPhone 8 |
| **Albums**: the full app, on what newer systems offer | Android 16+ | iOS 26+ (Liquid Glass) |

Behind them are a Go API with Postgres, live at https://albums.nelsul.com, and the shared account service [nelsul/accounts](https://github.com/nelsul/accounts) for login, profiles and friends. The UI is in Portuguese (pt-BR).

## What the apps do

**Both apps:** login with an email code, albums of every kind (trip, wedding, birthday, day out, night out, other) that the owner can edit, photos and videos sent in full quality in the background, captions, likes and comments, friends, inviting friends or joining with a code, album covers, notifications, and saving the originals to the phone (as new, or with the original date).

**Albums adds:**

- a gallery you pinch like Apple Photos (1 to 9 photos per row), and photos and videos full screen like Reels;
- each album kind's own look inside the album (trips in blue, weddings in paper and gold, birthdays with confetti, days out in green, nights out in neon);
- for trips, the **Roteiro** (the itinerary: days, stops, places and stays) and maps of the album's photos;
- the system around the app: the upload as a Live Activity (iOS) or Live Update (Android), a trip widget, sharing photos and Google Maps links into an album, Siri, Shortcuts and iPad (iOS), and shortcuts on the app icon (Android).

The plan behind the full app, and what's still missing (HDR, passkeys, push on Android), is in [docs/research/albums-full.md](docs/research/albums-full.md).

## Status

Version 0.1.1. Both iOS apps go to friends through TestFlight. Push notifications reach iOS; the Android apps look for new notifications every ~15 minutes until there are Firebase keys.

## Repository

| Folder | What |
|---|---|
| `api/` | Go API (chi, pgx, embedded SQL migrations), Postgres 17, S3-compatible storage (Cloudflare R2), and the media worker (libvips, ffmpeg). The contract with the apps: [api/API.md](api/API.md) |
| `android/` | `:core` (shared API client, login, uploads), `:lite` (Albums Lite) and `:full` (Albums). See [android/README.md](android/README.md) |
| `ios/` | `AlbumsKit` (Swift package), `Shared/`, `AlbumsLite/`, `Albums/` and its widget and share extensions. See [ios/README.md](ios/README.md) |
| `.github/workflows/` | CI on every pull request; a merge to `main` that touches the API deploys it |
| `docs/research/` | Research notes behind the stack, and the full app's plan |
| `docs/agents/` | Settings for the AI agent skills (issue tracker, labels, domain docs) |

To run everything locally (Postgres, S3, the account service and the API), see "Test locally first" in [AGENTS.md](AGENTS.md#test-locally-first).

## Screenshots

Early Albums Lite on Android (2026-11-30), on the emulator at 720×1280 (360×640 dp) with test data. The apps have changed since.

| Boas-vindas | Início | Viagem | Foto | Envio |
|---|---|---|---|---|
| ![](docs/screenshots/lite-boas-vindas.png) | ![](docs/screenshots/lite-inicio.png) | ![](docs/screenshots/lite-viagem.png) | ![](docs/screenshots/lite-foto.png) | ![](docs/screenshots/lite-envio.png) |

| Perfil | Amigos | Pessoas do álbum |
|---|---|---|
| ![](docs/screenshots/lite-perfil.png) | ![](docs/screenshots/lite-amigos.png) | ![](docs/screenshots/lite-pessoas.png) |
