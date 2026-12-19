# AGENTS.md

Guide for AI coding agents working in this repo. Humans: start with [README.md](README.md).

## The project

Albums are shared photo and video albums for events: trips, weddings, birthdays, and days and nights out. The owner is Nelson. There is one native app on each system, on one API: **Albums** for Android 11+ and for iOS 16+. It runs on small, weak phones (an iPhone 8, a 4.7" Android 11 phone) and uses what newer systems offer where they have it. Albums Lite, the separate app for old phones, was removed from both on 2026-12-19.

| Folder | What | Stack |
|---|---|---|
| `api/` | JSON API under `/api`. The contract with the apps is [api/API.md](api/API.md) | Go, chi, pgx, PostgreSQL 17, S3-compatible storage (Cloudflare R2 in production) |
| `android/` | `:core` (API, login, uploads, `Repo`) and `:full` (Albums, Android 11+). See [android/README.md](android/README.md) | Kotlin, Jetpack Compose, OkHttp, kotlinx.serialization, Coil 3, WorkManager, Media3 and MapLibre |
| `ios/` | Albums for iOS 16+ (`ios/Albums/`, with the `AlbumsWidgets` and `AlbumsShare` extensions). `AlbumsKit` (Swift package: API, login, Keychain), `Shared/` (`Repo`, `Uploader`, `Saver`, push) and the SwiftUI app. See [ios/README.md](ios/README.md) | Swift 6, SwiftUI, Nuke, XcodeGen |
| `.github/workflows/` | `ci.yml` (`check` for the API, `android` for the apps), `deploy.yml` (the API to production) | GitHub Actions |
| `docs/research/` | Why the stack is what it is, and the full app's plan (`albums-full.md`) | |

People, login, profiles and friends live in the shared account service ([nelsul/accounts](https://github.com/nelsul/accounts)). This API asks its internal API whose session a token is (`api/accounts.go`) and keeps a local `users` row per account. Never store passwords, codes or profile edits here.

## Rules

### Secrets and privacy (most important)

- **Never commit or print secrets**: `.env`, tokens, database passwords, server addresses, SSH keys, signing keys. The repo is **public**.
- Never put real people's email addresses in code, tests, commits, issues or PRs. Test people use `@example.test`.
- Before every push, check the diff and new files for anything secret-looking.

### Workflow

- Work on a branch and open a PR; never push to `main`.
- **Merging a PR that touches `api/`, `Dockerfile`, `docker-compose.yml` or the workflows deploys to production** (https://albums.nelsul.com, `.github/workflows/deploy.yml`). Treat a merge as a deploy. Production applies new migrations by itself when the API starts.
- CI's `check` job must pass: `gofmt`, `go vet`, `go test` (with a Postgres), and the Docker build.
- Merge with squash. Commit messages and PR descriptions are in English.

### API

- Update [api/API.md](api/API.md) with every endpoint change. The apps on people's phones run older versions: **add fields; don't rename or remove them**.
- Migrations are `api/migrations/NNN_name.sql`, applied in order when the API starts. Add a new numbered file; never edit one already on `main`.
- Every message people see is in **Portuguese (pt-BR)**, API errors included. Code, comments, commits and docs are in English.
- Albums someone isn't in answer 404, the same as albums that don't exist.

### Test locally first

```bash
docker compose -f docker-compose.dev.yml up -d --build  # Postgres :5437, SeaweedFS S3 :8336, and the media worker
docker compose -f accounts.dev.yml up -d --build        # account service on :8092 (internal :8093)
./dev.sh                                                # API on :8096
curl -H 'Authorization: Bearer tok-ana' http://localhost:8096/api/albums
cd api && TEST_DATABASE_URL=postgres://albums:albums@127.0.0.1:5437/albums go test ./...
```

- The local account service has test people Ana to Lia (`<handle>@example.test`), each with the fixed session `tok-<handle>`. Ana, Bruno, Carla and Davi are friends.
- **Media processing** (`api/process.go`) needs libvips and ffmpeg, which are in the Docker image, not on the Mac: locally it runs as the `worker` service of `docker-compose.dev.yml` (rebuild it with `--build worker` after changing `api/`). It runs two lanes, so a photo never waits behind a video: `PHOTO_WORKERS` (default 2) and `VIDEO_WORKERS` (default 1). The real processor's test runs in Docker against sample files: `docker build --target media-test -t albums-media-test . && docker run --rm -v /path/to/samples:/samples:ro albums-media-test`.
- **Test with realistic media** (iPhone HEIC, 4K/60 HDR video), and never commit real people's photos or screenshots of them: the repo is public.
- **Viagem import** (`api/import_viagem.go`, `api/import_viagem_roteiro.go`, `api/viagem/`): a one-off that brought viagem.nelsul.com, its Roteiro included, into the album "Curitiba". It matches people by email from a read-only export of the account service's database (`api/viagem/accounts.sql`) and runs on the server with `api/viagem/import-on-server.sh` (only checks and counts unless `APPLY=true`); its log is public, so it prints counts and ids, never emails, names or captions.
- `accounts.dev.yml` is a copy of the one in nelsul/accounts. Keep it the same.
- **Never send real emails or run migrations against production from a laptop.**

### Android

- **Android 11 (minSdk 30) is the floor**, and `./gradlew :full:lintDebug` shows no `NewApi`: what newer systems have (live blur, Live Updates) sits behind a version check with what older ones show instead.
- **The app must stay light on a cheap phone.** What it decodes, keeps in memory and blurs comes from `full/.../Tuning.kt` (Perfil › Desempenho, the same as iOS), never from a number written in a screen.
- **Keep Android 1:1 with iOS**: the same screens, words and choices, each with its system's own pieces.
- **Design for 360×640 dp first** (4.7" 720p). Touch targets ≥ 44 dp; controls stay clear of the status bar (top) and the navigation bar (bottom); photos go under them.
- **The app outside albums follows Apple Invites; each album kind has its own look inside the album** (and its frame on its card in the list), the same on Android and iOS: `AlbumPalette` and `KindDecor.kt`. Trips are an island in the spirit of Animal Crossing: New Horizons (sea green, cream paper, yellow), not Cotinha's blue. Don't restyle the app shell with an album's look.
- Stable library versions only, from `android/gradle/libs.versions.toml`.
- Check a change on the emulator at phone size, against the local stack (`android/README.md`), not only by building.
- Never log or print the session token; it lives only in `TokenStore` (Android Keystore).

### iOS

- **iOS 16 is the floor** (friends use an iPhone 8 and 8 Plus): `ObservableObject` (no `@Observable`), no `#Preview` or SwiftData. Apple's Xcode skills suggest iOS 17+ APIs; iOS 16 wins.
- **What only newer systems have goes through `Albums/UI/Compat.swift`** (Liquid Glass, the zoom transition, bouncing symbols), each with what older systems show instead; screens don't write `if #available` themselves. Maps are `MapCanvas` (MapKit's `MKMapView`), not SwiftUI's `Map`, which needs iOS 17. The debug launch argument `-legacy YES` takes the iOS 16 paths on a newer simulator.
- **The app must stay light on an iPhone 8** (2 GB of memory). What it decodes, keeps in memory and animates comes from `Albums/App/Tuning.swift` (Perfil › Desempenho), never from a number written in a screen. Its plan and design: [docs/research/albums-full.md](docs/research/albums-full.md).
- Check a change on the iPhone SE simulator (4.7") and on a current iPhone, and with `-legacy YES`.
- Edit `ios/project.yml`, never the generated `.xcodeproj`; run `xcodegen generate` after.
- Verify with `swift test` in `ios/AlbumsKit`, `xcodebuild build` for `generic/platform=iOS Simulator`, then the app on the iPhone SE (3rd generation) simulator with a screenshot, against the local stack.
- The same design rules as Android: 375×667 pt first, touch targets ≥ 44 pt, Apple Invites outside albums and the album's own look inside (`UI/Theme.swift`, `UI/KindDecor.swift`).
- **No warnings.** A clean build of `Albums` (Debug for the simulator, Release for `generic/platform=iOS`) and `build-for-testing` show zero warnings outside third-party packages. Fix a warning, don't silence it.
- Never edit signing or the team ID (`ios/Config/Local.xcconfig` is Nelson's), and add or change capabilities (`entitlements:` in `ios/project.yml`) only when Nelson asks.
- TestFlight: archive and upload as in [ios/README.md](ios/README.md#testflight); each upload needs a higher `CURRENT_PROJECT_VERSION`.
- **After a release, `api/release.json`** gets the new version, build and address of that app, once the APK is at its address and the TestFlight build is processed: older apps show a notice that sends people there (`GET /api/app/release`). Never point it at a build people can't get yet.

## Agent skills

### Issue tracker

Issues are tracked in this repo's GitHub Issues via the `gh` CLI. See `docs/agents/issue-tracker.md`.

### Triage labels

Default vocabulary: `needs-triage`, `needs-info`, `ready-for-agent`, `ready-for-human`, `wontfix`. See `docs/agents/triage-labels.md`.

### Domain docs

Single-context: one `GLOSSARY.md` and `docs/adr/` at the repo root. See `docs/agents/domain.md`.
