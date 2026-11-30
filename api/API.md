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
| `GET /api/me` | the person: `{id, name, handle, avatar_url}` (`id` is the Albums id) |
| `POST /api/me/sync` | copies the profile from the account service now, after the person changed it there |
| `POST /api/session/forget` | call before logging out at the account service, so this API stops trusting the session at once |

Without a valid session the API answers 401 `Entre para continuar.`. If the account service can't be reached, 503.

## Albums

An album is one event. `kind` is one of `trip`, `wedding`, `birthday`, `day_out`, `night_out`, `other`.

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

| | |
|---|---|
| `GET /api/albums` | the albums I'm in, newest event first |
| `POST /api/albums` `{kind, title, place?, starts_on?, ends_on?}` | 201 with the album; I'm its owner |
| `GET /api/albums/{id}` | one album. 404 if it doesn't exist or I'm not in it |
| `PATCH /api/albums/{id}` `{kind?, title?, place?, starts_on?, ends_on?}` | owner only. Only the fields sent change; `null` clears a date |
| `DELETE /api/albums/{id}` | owner only, 204. Gone for everyone |

Rules: `title` 1–80 letters, `place` up to 120, `ends_on` not before `starts_on`.

## Members and invites

Anyone in an album can share its `invite_code` (as a link or a QR code). Codes are 8 letters and digits without look-alikes (no 0/O, 1/I/L); the API accepts them in any case, with dashes or spaces.

| | |
|---|---|
| `GET /api/albums/{id}/members` | `[{id, name, handle, avatar_url, role, joined_at}]`, owner first |
| `DELETE /api/albums/{id}/members/{userId}` | 204. The owner removes someone, or a member removes themselves (leaves). The owner can't leave |
| `POST /api/albums/{id}/invite-code` | owner only: `{invite_code}`, a new code. Old links stop working; people already in stay |
| `GET /api/invites/{code}` | before joining: `{album_id, kind, title, place, starts_on, ends_on, member_count, owner: {id, name, handle, avatar_url}, is_member}`. 404 `Convite inválido ou expirado.` |
| `POST /api/invites/{code}/join` | joins and answers with the album. Joining twice is fine |
