# The photo grid: why it fills slowly, and what to do about it

> **Analysis (2026-12-18).** Nothing here is built or deployed. Measured on the full iOS app (Release build against production, iPhone 18 Pro simulator on the Mac's network) in the album "Curitiba" (1,281 items). One network and one session: the numbers show the shape of the problem, not what every phone sees. What was measured and what was only calculated is marked. The Cloudflare facts were read in its docs on this date.

## The short answer

- **The grid is limited by the number of requests, not by bytes.** Each tile is one HTTPS request to R2 that takes about half a second to *start* answering, and only 6 run at a time. That's about 11 tiles a second. Once the answer starts, a tile downloads in about 15 ms.
- **Blocks made by the server (3×3, 5×5…) attack the right thing**, the number of requests, and that's their whole gain: a sheet weighs about the same as its tiles (measured: 3 to 14% less). Baked into fixed sheets they bring a lot of machinery, because sheets follow the feed's order and that order changes.
- **The same gain comes cheaper from blocks made on request**: the app asks for the tiles of the screen it's showing and gets them in one answer. Nothing is baked, so nothing goes stale.
- **Dense levels download nine times the pixels they show.** Every level from 3 per row to 15 uses the 480 px thumbnail (44 KB). At 9 per row a tile is 134 px wide.

Recommended, in this order:

1. **Apps only, now:** more requests at a time (6 → 16). A few lines per app, no server change. Done in the full iOS app: 11 → about 43 tiles a second in one measured run.
2. **Server, additive:** a small thumbnail (160 px) and an endpoint that answers many of them at once, used from 7 per row up. A screen at 9 per row goes from 180 requests and 7.9 MB to one request of about 1.1 MB (calculated).
3. **Not now:** fixed sheets, and Cloudflare's cache in front of R2 (worth a test, but it isn't a sure win for private albums; see below).

## What was measured

| | |
|---|---|
| Thumbnail (480 px square WebP, Q 78) | mean 44 KB, median 42 KB, 18 KB to 71 KB (10th to 90th percentile), over 136 files in the app's disk cache |
| Time until R2 starts answering a thumbnail | median 523 ms, 689 ms at the 90th percentile, over 122 requests |
| Time to download it after that | about 15 ms (the whole request: median 538 ms) |
| The API itself (`albums.nelsul.com`, small answers) | median 247 ms |
| Requests at a time | 6 connections, each one request after the other |
| Protocol | HTTP/1.1 on all 69 connections of the session, R2's and the API's |
| Tiles a second while the grid filled | 10 to 11 |

Where the 6 comes from: Nuke loads 6 pictures at a time (`dataLoadingQueue`) and `URLSession` opens 6 connections per host; with HTTP/1.1 a connection carries one request at a time. On Android, OkHttp allows 5 requests per host.

Connections are also reopened often (69 TLS handshakes in 14 minutes), so some tiles pay a handshake on top.

### What that means per level (calculated)

A screen of an iPhone 17 (402 × 874 pt), at 11 tiles a second and 44 KB a tile:

| Per row | Tile on screen | Tiles on a screen | Today |
|---|---|---|---|
| 3 | 402 px | 21 | 21 requests, 0.9 MB, about 2 s |
| 5 | 241 px | 55 | 55 requests, 2.4 MB, about 5 s |
| 7 | 172 px | 112 | 112 requests, 4.9 MB, about 10 s |
| 9 | 134 px | 180 | 180 requests, 7.9 MB, about 16 s |

It doesn't feel that bad every time: the placeholder shows at once, a tile seen at 3 per row is the same file at 9 per row, and the second visit comes from disk. The cost shows on the first visit to a dense level and on a fast scroll through photos not seen yet.

### What smaller tiles and sheets would weigh (measured, with a caveat)

81 real thumbnails from the cache, resized and encoded again on the Mac. The Mac has no WebP encoder, so this used Apple's JPEG at quality 0.78, which came out 2.03× heavier than the server's WebP at the same 480 px. The WebP column divides by that: an estimate.

| Tile | JPEG, one by one | In a 9×9 sheet, per tile | WebP, estimated |
|---|---|---|---|
| 480 px | 88.6 KB | | 43.7 KB (the real one) |
| 240 px | 25.9 KB | 25.1 KB | about 13 KB |
| 160 px | 12.9 KB | 12.1 KB | about 6 KB |
| 120 px | 8.4 KB | 7.3 KB | about 4 KB |
| 96 px | 5.6 KB | 4.8 KB | about 3 KB |

- A sheet saves 3 to 14% of the bytes of its tiles, whatever its size (3×3 to 9×9 gave the same per tile). The gain of a sheet is the requests it replaces.
- A smaller tile saves a lot: 160 px is about a seventh of 480 px.
- Decoding 81 tiles of 160 px took 13 ms one by one and 4 ms as one sheet. Neither matters next to the network.

## The options

### A. Fixed sheets made by the media worker (the idea as proposed)

The worker joins the thumbnails of an album into sheets of N×N in the feed's order; the app downloads a sheet and cuts the tiles out.

What it gives: 180 tiles at 9 per row become 3 sheets of 9×9 at 160 px, about 470 KB each (estimated). Three requests instead of 180.

What it costs:

- **The order changes.** The feed is sorted by when the photo was taken. Someone sending last week's photos today puts them in the middle, and every sheet after that point is wrong: made again on the server and downloaded again on every phone. Sheets by a stable key (the order of arrival, say) don't break, but then one screen's tiles are scattered over many sheets, and the gain goes.
- **Deleting a photo** means making its sheet again, or the photo stays inside it.
- **One set per size.** A 3×3 sheet for 3 per row is 1440 px of 480 px tiles (about 390 KB): the levels that need big tiles gain the least, and each size is another set to keep right.
- **Four apps cache by tile** (Nuke and Coil, keyed by the picture). Sheets need a cache of sheets, cutting, and the pinch's reuse of decoded tiles redone, in each app.
- Photos still being sent have no thumbnail and stay outside the sheets.

It fits a library that is written once. An album where nine people send for weeks is the opposite case.

### B. Blocks on request: one answer with many small thumbnails

`POST /api/albums/{id}/thumbs` with a list of ids answers them as one stream (each one: its id, its length, its bytes). The app asks for the screen it's showing and what's just ahead, and stores each tile in its picture cache under the usual key, so the grid's code doesn't change.

- Nothing is baked: late photos, deleted photos, the day filter and every level just work.
- One request of about 250 ms instead of 180 of about 520 ms. At 160 px, a screen at 9 per row is about 1.1 MB (calculated).
- **The bytes pass through the API server**, which nothing does today. At 6 KB a tile that's small: all 1,281 small thumbnails of "Curitiba" are about 8 MB, so the server can keep them on its own disk and not ask R2 again.
- Access is the session token the API already checks. No signed URL.
- Additive: older apps never call it.

### C. Cloudflare's cache and HTTP/2 in front of R2

A custom domain on the bucket, instead of the S3 address. From Cloudflare's docs:

- Custom domains speak HTTP/1.1 and HTTP/2 (not HTTP/3). The docs don't say what the S3 address speaks; here it answered HTTP/1.1.
- They go through Cloudflare's cache, but only some file types by default (a rule caches the rest).
- **Signed URLs don't work on a custom domain.** Keeping the photos private there needs token authentication in the WAF (Pro plan or above) or a Worker that checks the token (free plan: 100,000 requests a day and 10 ms of CPU each; a dense screen is 180 requests).
- Reads cost $0.36 per million after 10 million a month, and leaving R2 is free.

Why it's not first: the cache helps pictures many people ask for from the same place. An album has a handful of members, so most requests would still go to R2. What's left is HTTP/2 (many requests on one connection), which only helps if the apps also raise their own limit of 6, and if R2 through the custom domain doesn't keep the half second. That half second is the thing to measure before deciding, and it needs the domain set up to measure it.

### D. More requests at a time, in the apps

- iOS: `dataLoadingQueue.maxConcurrentOperationCount` and the picture session's `httpMaximumConnectionsPerHost`, 6 → 16 (`ImagePipeline` is set up in `ios/Albums/App/AlbumsApp.swift`; Lite has its own).
- Android: `Dispatcher.maxRequestsPerHost`, 5 → 16, on the client the picture loaders use (`Http.client` in `android/core`, shared with the API calls; `FullApp.kt` and `LiteApp.kt` hand it to Coil).

**Done in the full iOS app, and measured** (same simulator and network, an empty picture cache, 9 per row, the album opened and scrolled two screens down; one run each, minutes apart):

| | 6 at a time | 16 at a time |
|---|---|---|
| Tiles a second while the grid filled | 10.7 (276 in 25.9 s) | about 43 (454 in about 10.5 s) |
| Most answers in one second | 21 | 62 |
| Time until R2 starts answering, median | 491 ms | 279 ms |
| The first screen of the album (64 pictures) | 4.9 s | 3.4 s |

More than the 16/6 the arithmetic gives: each request also started answering sooner. One run doesn't say why (it may be the hour), so the safe reading is "at least 2.5×". Requests cancelled by scrolling were the same (73 and 70), and nothing failed.

The arithmetic, for the apps not changed yet: about 29 tiles a second instead of 11 (calculated, if R2 answers 16 as it answers 6): 2 s → 1 s at 3 per row, 16 s → 6 s at 9 per row. At 44 KB a tile that's about 10 Mbit/s, so on a slow connection the bytes become the limit, which is what E is for. More connections also mean more handshakes and more radio; Lite, made for weak phones, should go up less (to 10, say).

### E. A small thumbnail for the dense levels

The worker makes a second square, 160 px, next to the 480 px one (`api/process.go`), the feed carries it as a new field (`thumb_small_url`), and the apps use it from 7 per row up, on the map's pins (50 pt) and in the activity list. Existing photos need a one-off job that makes it from the 480 px file.

About 6 KB instead of 44 KB. Alone it doesn't change the number of requests, so on a good connection it changes little; with B or D it's what keeps a dense screen near 1 MB.

Not this: the small picture inside the feed's JSON, like the placeholder. 1,281 of them would add megabytes to an answer every album opening waits for.

## What each one would do (calculated)

Time to fill one screen not seen before, on the connection measured:

| Per row | Today | D alone | D + E | B + E |
|---|---|---|---|---|
| 3 | 2 s, 0.9 MB | 1 s | (480 px stays) | (480 px stays) |
| 5 | 5 s, 2.4 MB | 2 s | (480 px stays) | (480 px stays) |
| 7 | 10 s, 4.9 MB | 4 s | 4 s, 0.7 MB | under 1 s, 0.7 MB |
| 9 | 16 s, 7.9 MB | 6 s | 6 s, 1.1 MB | about 1 s, 1.1 MB |

## The plan this points to

1. **D in the four apps.** No server change, nothing to deploy. Done in the full iOS app (above); Lite and the two Android apps are next, each measured the same way, and all of them on a real phone on mobile data too.
2. **E, then B, on the server**, each additive: a migration for the small thumbnail's key, the worker, the one-off job, the new field and the new endpoint in `api/API.md`. Merging that deploys the API, so it goes in its own PR when Nelson decides.
3. **The apps use B from 7 per row up**, falling back to one request per tile on a server without it.
4. Look at C again if the app grows past a few people per album, or if step 1 shows R2 slowing down under 16 connections.

## What this didn't measure

- A real phone, mobile data, Android.
- The time to fill a screen, end to end: the table is the request rate times the tile count. The simulator's log drops lines under load, so its counts are a floor; the times per request are sound.
- WebP at the smaller sizes (estimated from JPEG).
- R2 through a custom domain, and how many connections R2 takes before it slows down.
