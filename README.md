# Albums

Shared photo and video albums for events: trips, weddings, birthdays, and days and nights out with friends. Everyone at the event adds their photos and videos in full quality, and the album has its own look for each kind of event.

There are two native apps, built Android first:

- **Albums Lite**: Android 11+, made to work well on small, simple phones (4.7", 720p).
- **Albums**: Android 16+, which uses the newer system features (live blur, Live Updates, the embedded photo picker, Ultra HDR, and Android 17 features behind version checks).

Behind them are a Go API with Postgres, live at https://albums.nelsul.com,, and the shared account service [nelsul/accounts](https://github.com/nelsul/accounts) for login, profiles and friends. The UI is in Portuguese (pt-BR).

## Repository

| Folder | What |
|---|---|
| `api/` | Go API (chi, pgx, embedded SQL migrations), Postgres 17 |
| `docs/research/` | Research notes behind the stack decisions |
| `docs/agents/` | Settings for the AI agent skills (issue tracker, labels, domain docs) |

Design prototypes for Albums Lite (360×640 dp) are on a canvas outside the repo.
