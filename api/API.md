# Albums API

The contract between the API and the apps. Every change to an endpoint updates this file. Installed apps run older versions, so **add fields; don't rename or remove them**.

All bodies are JSON. Errors are `{"error": "..."}` with a message in Portuguese, ready to show. Dates are `YYYY-MM-DD`; times are RFC 3339.

## Login

People log in at the account service ([nelsul/accounts](https://github.com/nelsul/accounts)): `POST /api/auth/request-code`, then `POST /api/auth/verify`, which answers with the session in the `nelsul_session` cookie. The apps keep that token and send it to this API as:

```
Authorization: Bearer <session token>
```

Web pages under nelsul.com may send the `nelsul_session` cookie instead. Requests that change data and carry an `Origin` header are refused unless the origin is in `ALLOWED_ORIGINS`. The apps send no `Origin`.

| | |
|---|---|
| `GET /api/health` | `{"ok": "true"}`, no login |
| `GET /api/app/release` | no login. The newest build of each app people can install: `{"android": {"version": "0.2.3", "build": 7, "url": "https://albums.nelsul.com/api/app/android/Albums-0.2.3-android.apk"}, "ios": {"version": "0.2.3", "build": 8, "url": "https://beta.itunes.apple.com/v1/app/…"}}`. An app whose own build (Android's `versionCode`, iOS's `CFBundleVersion`) is lower than `build` shows a notice: Android offers the APK at `url`, iOS sends people to TestFlight (`url` is the app's page there). It is `api/release.json`, changed with every release; `APP_RELEASE` (the same JSON, in the environment) replaces it on a local stack |
| `GET /api/app/android/{file}` | no login. The Android APK by its name (`Albums-x.y.z-android.apk`, nothing else): 302 to a signed address of the file in the bucket (`apps/`), 404 when it isn't there. A browser downloads it. The file gets there with `albums put-app <file>`, run on the server |
| `GET /api/me` | the person: `{id, name, handle, avatar_url}` (`id` is the Albums id) |
| `POST /api/me/sync` | copies the profile from the account service now, after the person changed it there |
| `POST /api/session/forget` | call before logging out at the account service, so this API stops trusting the session at once |

Without a valid session the API answers 401 `Entre para continuar.`. If the account service can't be reached, 503.

## Albums

An album is one event. `kind` is one of `trip`, `wedding`, `birthday`, `day_out`, `night_out`, `christmas`, `other`.

`christmas` ("Natal": a family dinner, an office party, a Secret Santa exchange) came later. Apps older than it show those albums as `other`, since both apps map a kind they don't know to Other, and they can't pick it. Albums Lite 0.1.1 on Android also sends the kind it shows with every edit, so an owner editing a Christmas album there would turn it into `other`. To keep it, a `PATCH` with `kind: "other"` on an album of a kind the app doesn't know leaves the kind as it is. Apps from this version on list the kinds they know in the `X-Albums-Kinds` header of the `PATCH` (`trip,wedding,birthday,day_out,night_out,christmas,other`); without it, the API takes the first six (all but `christmas`).

```json
{
  "id": "uuid",
  "kind": "trip",
  "title": "Praia do Rosa",
  "place": "Imbituba, SC",
  "starts_on": "2027-01-12",
  "ends_on": "2027-01-18",
  "invite_code": "UHYG9WQ4",
  "role": "owner",
  "member_count": 14,
  "created_by": "uuid",
  "created_at": "…",
  "updated_at": "…"
}
```

`role` is the viewer's: `owner` (who created it) or `member`. `starts_on` and `ends_on` may be null.

`cover_url` (signed, omitted when unset) is the cover the owner chose, and `cover_media_id` is set when it's one of the album's photos. Without them, the apps show the newest photo: `auto_cover_url` (signed) is that photo's screen-sized version, so the apps don't need a feed page per album; it's always sent, `""` when the album has no picture yet or the owner chose a cover.

| | |
|---|---|
| `GET /api/albums` | the albums I'm in, newest event first |
| `POST /api/albums` `{kind, title, place?, starts_on?, ends_on?}` | 201 with the album; I'm its owner |
| `GET /api/albums/{id}` | one album. 404 if it doesn't exist or I'm not in it |
| `PATCH /api/albums/{id}` `{kind?, title?, place?, starts_on?, ends_on?}` | owner only. Only the fields sent change; `null` clears a date. `kind: "other"` keeps a kind the app doesn't know (header `X-Albums-Kinds`, above). The kind is only how the album looks: changing it keeps everything, a trip's dates and Roteiro (places, stops, stays) included, so they're there when it's a trip again |
| `DELETE /api/albums/{id}` | owner only, 204. Gone for everyone, with its photos and videos, their likes and comments, and its Roteiro (the apps offer it as "Apagar álbum" in the album's menu, in "Editar álbum" and in its people) |

Rules: `title` 1–80 letters, `place` up to 120, `ends_on` not before `starts_on`.

### Cover

Only the owner:

| | |
|---|---|
| `PUT /api/albums/{id}/cover` `{media_id}` | one of the album's photos or videos as the cover (its display version, or the poster). 400 `Essa foto não está neste álbum.` |
| `PUT /api/albums/{id}/cover` with a JPEG or WebP body | a photo of its own (the app sends it framed and resized; up to 4 MB). `Content-Type: image/jpeg` |
| `DELETE /api/albums/{id}/cover` | back to automatic |

All three answer the album. A chosen photo that's deleted makes the cover automatic again.

## Members, invites and requests

Getting into an album takes two people:

- **The owner invites a friend** (friends come from the account service, so by account id). The friend accepts or declines.
- **Anyone with the code or the QR asks to join**, and the owner approves or declines. Codes are 8 letters and digits without look-alikes (no 0/O, 1/I/L); the API accepts them in any case, with dashes or spaces. Anyone in an album can share its `invite_code`.

Until then they see only the album's preview: its cover, name, dates and owner. Never its photos or its people; the album's own endpoints answer 404 for them.

The preview:

```json
{"album_id": "uuid", "kind": "trip", "title": "Praia", "place": "", "starts_on": null, "ends_on": null, "member_count": 3,
 "owner": {"id": "uuid", "name": "Ana", "handle": "ana", "avatar_url": ""}, "cover_url": "https://…",
 "state": "requested", "is_member": false, "invited_by": {…}, "since": "…"}
```

`state` is where I stand: `member`, `invited` (waiting for my answer), `requested` (waiting for the owner) or `""`. `cover_url` is the chosen cover, else the newest photo, or absent. `invited_by` and `since` come only in my waiting list.

| | |
|---|---|
| `GET /api/albums/{id}/members` | `[{id, name, handle, avatar_url, role, joined_at}]`, owner first |
| `DELETE /api/albums/{id}/members/{userId}` | 204. The owner removes someone, or a member removes themselves (leaves). The owner can't leave |
| `POST /api/albums/{id}/invite-code` | owner only: `{invite_code}`, a new code. Old links stop working; people already in stay, and pending requests too |
| `GET /api/invites/{code}` | the preview. 404 `Convite inválido ou expirado.` |
| `POST /api/invites/{code}/join` | someone in, or someone invited (who joins now): 200 with the album. Anyone else asks the owner: **202** with the preview (`state: "requested"`). Asking twice is fine |
| `GET /api/albums/waiting` | my side: albums I'm invited to and albums I asked to join, newest first, as previews |
| `POST /api/albums/{id}/invite/accept` | 200 with the album. 404 when there's no invite |
| `POST /api/albums/{id}/invite/decline` | 204. Nobody is told |
| `DELETE /api/albums/{id}/request` | 204: I don't want to join anymore |
| `GET /api/albums/{id}/invites` | owner only: `{invited: [...], requests: [...]}`, each `{id, name, handle, avatar_url, since}`, with `invited_by` for invites |
| `POST /api/albums/{id}/invites` | owner only, `{account_id}`: `{person, state}`. `invited`, or `member` when they had already asked (let in now). 409 when already in, 404 for an unknown account |
| `DELETE /api/albums/{id}/invites/{userId}` | owner only: takes an unanswered invite back |
| `POST /api/albums/{id}/requests/{userId}/approve` | owner only: 200 with the new member; they're told |
| `DELETE /api/albums/{id}/requests/{userId}` | owner only: declines. Nobody is told; they can ask again |

## Photos and videos

The originals are kept as sent, in full quality, in a private bucket (Cloudflare R2). The app uploads **straight to the bucket** in parts, with presigned URLs, so big videos never pass through the API and an upload can resume after the app is closed.

```json
{
  "id": "uuid",
  "album_id": "uuid",
  "kind": "photo",
  "content_type": "image/heic",
  "size_bytes": 3481234,
  "original_name": "IMG_0001.HEIC",
  "taken_at": "2027-01-12T21:00:00Z",
  "taken_guessed": false,
  "status": "ready",
  "uploader": {"id": "uuid", "name": "Bia", "handle": "bia", "avatar_url": ""},
  "created_at": "…",
  "url": "https://…",
  "processing": "done",
  "width": 1200,
  "height": 1600,
  "duration_s": null,
  "placeholder": "data:image/jpeg;base64,…",
  "thumb_url": "https://…",
  "display_url": "https://…",
  "poster_url": "",
  "video_url": "",
  "preview_url": "",
  "caption": "Jardim Botânico",
  "lat": -25.4419,
  "lng": -49.2399,
  "like_count": 3,
  "liked": true,
  "comment_count": 2
}
```

- `kind` is `photo` or `video`. `status` is `uploading` until the upload completes, then `ready`.
- **Optimized versions**, as in Apple Photos: once the original is in, the media worker makes them and `processing` goes from `pending` to `done` (or `failed`; the original is still there). Use, from the best available down:
  - grid: `thumb_url` (480 px square WebP) → `preview_url` → `placeholder`;
  - full screen: `display_url` (photos, longest side 1600 px WebP) or `poster_url` (videos) → `preview_url` → `thumb_url` → `url` (the original);
  - video playback: `video_url` (720p H.264 MP4, ~2.5 Mbps) → `url`;
  - `placeholder` is a ~24 px JPEG as a `data:` URI (about 1 KB): blur it and show it at once.
- `width`, `height` (of the display or video version) and `duration_s` (videos) come with processing.
- `taken_at` comes from the phone (EXIF or video metadata) and may be null. The moment of an item, for its place in every feed, is `taken_at`, else `created_at` (when it was sent).
- `taken_guessed`: the file had no date (it came through a chat app, it's a screenshot) and it was added more than a day after the album's last day, so the server put it at **the album's first day, noon in Brazil**, in `taken_at`. Its day is likely and its hour means nothing: show the day without the time. The guess follows the album's days when they change, and a date read from the file replaces it. Sent during the album's days, or with no days on the album, such an item keeps `taken_at` null.
- `caption` is what the sender wrote (may be empty). `lat` and `lng` are where it was taken, read from the file's GPS by the media worker (null when unknown, and until processed).
- `like_count` and `comment_count` count everyone's; `liked` says whether the person asking liked it. They come with the feed and with `GET /api/media/{id}`.
- `url` reads the original and only comes with `ready` media. It is signed once per UTC day, so it stays the same all day: **cache by the path without the query**, which never changes.
- Accepted types: `image/jpeg`, `image/heic`, `image/heif`, `image/png`, `image/webp`, `image/avif`, `image/x-adobe-dng` (iPhone ProRAW), `video/mp4`, `video/quicktime`, `video/3gpp`, `video/webm`. Photos can be up to 200 MB and videos up to 4 GB.

### Uploading

1. `POST /api/albums/{id}/media` `{filename, content_type, size, taken_at?}` → 201 `{media, part_size, part_count}`. Any member can add. `part_size` is 16 MiB; the last part is whatever is left.
2. `POST /api/media/{id}/parts` `{parts: [1, 2, …]}` → `{parts: [{number, url}]}`, up to 100 per call. Each URL works for an hour; an app resuming later asks again.
3. Optional but recommended, right after starting: `PUT /api/media/{id}/preview` with a low-res JPEG or WebP of the file (about 480 px, up to 512 KB, `Content-Type: image/jpeg`), 204. The album shows it to everyone while the original uploads and is processed; it's dropped once the versions exist.
4. `PUT` each part's bytes to its URL (no extra headers) and keep the `ETag` response header.
5. `POST /api/media/{id}/complete` `{etags: ["…", …]}`, in part order → the `ready` media. If the stored file doesn't have the announced size, it's dropped (400) and the app starts again. Safe to ask again: a `complete` whose answer was lost (the connection dropped) is answered with the `ready` media if it hadn't been marked yet, or 409 if it had.

Only the uploader asks for parts or completes. An upload left unfinished for 3 days is cancelled.

### Reading and deleting

| | |
|---|---|
| `GET /api/albums/{id}/media?limit=&before=` | the feed: `{items: [media], next}`. Ready items, and items still uploading that have a preview; newest moment first (`taken_at`, else when sent). `limit` 1–500 (default 50; older servers allow up to 100); pass `next` as `before` for the next page; `next` is null on the last page |
| `GET /api/feed?limit=&before=` | the home feed: the same as an album's feed (items, order, `limit`, `before`/`next`), over every album the person is in. Each item's `album_id` says which album it is from |
| `GET /api/media/{id}` | one item (an upload in progress only for the uploader, or once it has a preview) |
| `PATCH /api/media/{id}` `{caption}` | the item with its new caption (up to 2000 characters, trimmed). Only the uploader |
| `DELETE /api/media/{id}` | 204. The uploader or the album's owner. Cancels an upload in progress |

Deleting an album, or one item, deletes the originals and every version from the bucket, and its likes and comments.

### Likes and comments

Anyone in the album can like and comment on its photos and videos (ready, or uploading with a preview). Outside the album, all of these answer 404.

```json
{"id": "uuid", "media_id": "uuid", "author": {"id": "uuid", "name": "Bia", "handle": "bia", "avatar_url": ""}, "body": "Que vista!", "created_at": "…"}
```

| | |
|---|---|
| `PUT /api/media/{id}/like` | likes it → `{like_count, liked}`. Liking twice is fine |
| `DELETE /api/media/{id}/like` | takes the like back → `{like_count, liked}`. Fine if there was none |
| `GET /api/media/{id}/likes` | who liked it: `[{id, name, handle, avatar_url}]`, most recent first |
| `GET /api/media/{id}/comments` | the comments, oldest first (up to 500) |
| `POST /api/media/{id}/comments` `{body}` | 201 with the comment. 1 to 1000 characters, trimmed. 400 `Escreva alguma coisa.` when empty |
| `DELETE /api/comments/{id}` | 204. Its author, whoever sent the photo, or the album's owner; 403 for anyone else in the album |

## Roteiro (trips)

A trip's itinerary: places, each day's stops, and where people sleep. Everyone in the album reads it; **only the owner** changes it and marks "Fomos!" (403 otherwise). Anyone in the album can add their photos to a place.

| Method | Path | Notes |
|---|---|---|
| `GET` | `/api/albums/{id}/roteiro` | → `{places, stops, stays, days}`. Places are the whole trip's (the apps' "Lugares"); a stop puts one on a day, and a place can be on no day or on several. Place: `{id, name, category: comer\|passeio\|outro, address, lat, lng, hours, note, link, photos}`; `photos` are media ids, those added by hand (newest first) then the album's photos taken within 150 m; `images` are `[{id, url}]`, pictures the owner added to the place (oldest first). Stop: `{id, day, time, place_id, label, transport, note, visited_at}`, ordered by day and position. Stay: `{id, kind: casa\|hotel\|airbnb, name, address, lat, lng, link, check_in, check_out, guests}` (`guests`: user ids). `days`: `[{day, title, note}]`, only days with a title or note |
| `POST` | `/api/albums/{id}/roteiro/places` | `{name, lat, lng, category?, address?, hours?, note?, link?}` → the place (201). `link` must be `https://` |
| `PATCH` / `DELETE` | `/api/albums/{id}/roteiro/places/{placeId}` | Any of the fields / 204. Stops that used a deleted place keep its name as `label` |
| `POST` | `/api/albums/{id}/roteiro/places/{placeId}/images` | Owner only. Body: one JPEG or WEBP (≤ 4 MB; the apps send 1600 px JPEG), `Content-Type` set → the place (201). Max 12 per place |
| `DELETE` | `/api/albums/{id}/roteiro/places/{placeId}/images/{imageId}` | Owner only. 204 |
| `POST` | `/api/albums/{id}/roteiro/places/{placeId}/photos` | `{media_id}` (a photo of this album) → 204. Anyone in the album |
| `DELETE` | `/api/albums/{id}/roteiro/places/{placeId}/photos/{mediaId}` | Whoever added it, or the owner. 204 |
| `PUT` | `/api/albums/{id}/roteiro/days/{YYYY-MM-DD}` | `{stops: [{id?, time, place_id \| label, transport, note}], title?, note?}` replaces the day, in the order sent (max 40). Send each existing stop's `id` to keep its id and its "Fomos!". A stop of another day sent with its `id` **moves** here (it leaves that day), which is how a place changes days. → the whole roteiro |
| `POST` | `/api/albums/{id}/roteiro/stops/{stopId}/visited` | `{visited}` → `{visited_at}`. One tick for the whole group |
| `POST` | `/api/albums/{id}/roteiro/stays` | `{kind, name, lat, lng, address?, link?, check_in?, check_out?, guests?}` → the stay (201). Guests not in the album are left out |
| `PATCH` / `DELETE` | `/api/albums/{id}/roteiro/stays/{stayId}` | Any of the fields (`""` clears a date; `guests` replaces the list) / 204 |

### Finding places (free)

| Method | Path | Notes |
|---|---|---|
| `GET` | `/api/places?q=&lat=&lng=` | OpenStreetMap places through Photon, ranked near `lat`/`lng` → `[{name, detail, lat, lng, hours?}]` (max 8). `q` is 2–100 characters. Cached for a day. 502 when Photon doesn't answer |
| `POST` | `/api/places/from-link` | `{url}`: a Google Maps link, or the text Google Maps shares (the link is taken out of it) → `{name, detail, lat, lng, link}`. Short links are followed only through Google's hosts, and the page is never read: name and position come from the URL, the address from Photon. 400 for other links, 422 when the link holds no place |

## Notifications

What happened that I should know, in albums I'm in (and invites to albums I'm not in yet). Nobody is told about their own actions.

| `kind` | When | |
|---|---|---|
| `like` | someone liked my photo | taken back with the like while unread |
| `comment` | someone commented on my photo | |
| `media` | someone sent photos or videos to an album I'm in | one per sender and album, `count` going up while unread and within 6 h |
| `joined` | someone joined my album (accepting an invite) | |
| `invite` | someone invited me to an album | shown while I'm not in the album yet; gone once I answer or the invite is taken back |
| `request` | someone asks to join my album | gone once answered |
| `approved` | the owner let me in | |

```json
{"id": "uuid", "kind": "media", "text": "Bruno enviou 3 fotos e vídeos em Praia.", "actor": {"id": "uuid", "name": "Bruno", "handle": "bruno", "avatar_url": ""},
 "album_id": "uuid", "album_title": "Praia", "media_id": "uuid", "thumb_url": "https://…", "count": 3, "created_at": "…", "read": false}
```

`text` is ready to show, in Portuguese, so apps show kinds added later too. `media_id` and `thumb_url` come for kinds about a photo (the newest one, for `media`).

| | |
|---|---|
| `GET /api/notifications?before=` | `{items, next, unread}`, newest first, 50 at a time; pass `next` as `before` |
| `GET /api/notifications/unread` | `{unread}`: for the bell's badge and the apps' background checks |
| `POST /api/notifications/read` | 204, everything read (the apps call it when the list opens) |

Leaving or being removed from an album takes its notifications away.

### Push

The apps register their device for system notifications; each new notification is pushed to the person's devices within a few seconds, with the same `text`, the badge set to the unread count, and `album_id`, `media_id` and `kind` in the payload (a tap opens the photo, else the album). Only notifications from the last hour are pushed, each once.

| | |
|---|---|
| `POST /api/me/devices` `{token, platform, app, sandbox}` | 204. `platform` is `ios` (APNs; `android` is accepted for later), `app` the bundle id, `sandbox` true for development builds. Registering the same token again moves it to the person signed in |
| `DELETE /api/me/devices/{token}` | 204, on signing out |

APNs answers that a token is gone delete it. The server pushes only when `APNS_KEY` (the .p8 key, PEM), `APNS_KEY_ID` and `APNS_TEAM_ID` are set.
