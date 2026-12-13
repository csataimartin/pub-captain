# PubCaptain

**TACTICAL PUB NAVIGATION**

PubCaptain is a universal Flutter application for iOS, Android, and Web PWA that turns nearby pubs and bars into live compass targets. It uses a strict matte-black tactical HUD, OpenStreetMap data, live GPS, and native or browser heading sensors.

## Implemented Features

- Dark tactical onboarding with PubCaptain branding and major-city quick selection
- 700 ms debounced OpenStreetMap Nominatim city autocomplete
- Auto-detect city through reverse geocoding
- Mandatory geolocation and compass/sensor access before entering navigation
- iOS Safari and Android Chrome browser orientation permission/interoperability support
- Repository pattern with `VenueRepository` and `OsmOverpassVenueRepository`
- Overpass API pub/bar search within a 5 km radius and a 25-second query timeout
- One-fetch venue caching with explicit refresh control
- Local distance sorting and bearing calculation
- Draggable, searchable pub selection bottom sheet
- Custom-painted antique pirate brass compass with cardinal markings and target-bearing needle
- Live heading, bearing, GPS accuracy, distance, meters/feet unit toggle
- 15 meter / 50 foot arrival detection with green ring and heavy haptic impact
- Responsive 430 px tactical frame on wide web displays
- PWA manifest and HTTPS-ready web configuration
- iOS Safari `webkitCompassHeading` and Android Chrome `alpha` browser compass handling
- Resilient Overpass venue retrieval using browser-compatible GET requests with fallback hosts
- Bounded Web GPS resolution and venue-service fallbacks with actionable refresh/error states
- Auto-detect city now starts browser compass permission and heading listening in the same user gesture
- Overpass mirrors run in parallel with 6-second limits for faster pub/bar loading
- Venue discovery now centers on live GPS coordinates and includes close pubs within 5 km using bounded Nominatim fallback searches.
- Compass target alignment triggers native haptics on mobile apps and navigator vibration on supported Android browsers; iOS Safari may not expose Web vibration hardware.
- Automatic winter-season snowfall animation from December through February
- Appearance mode menu with Pirate Compass and Modern Find My-style arrow compass; preference persists across launches
- Modern dark mode keeps winter snowfall; Pirate brass mode uses the antique compass face
- Pirate appearance uses warm brown/parchment backgrounds; Modern appearance retains matte-black surfaces and winter snowfall
- Hungarian pub-tour planner on Web, Android, and iOS, with automatic nearest-neighbour + 2-opt selection and manual pub search/reordering
- Saved tours use the shared PHP API, support read-only share links, and render OSM walking routes on an interactive map; venue search falls back to bounded Nominatim results when Overpass is unavailable
- OpenRouteService foot-walking directions are optional; clearly labelled distance/time estimates are used when routing is unconfigured or unavailable

## Architecture

```text
lib/
├── main.dart                   App state, onboarding, compass UI, bottom sheet
├── models.dart                 PubCity and PubVenue domain models
├── venue_repository.dart       Abstract VenueRepository interface
├── osm_repository.dart         Nominatim + Overpass implementation
├── tour_models.dart             Tour, stop, and walking-route domain models
├── tour_repository.dart         Shared PHP tours API client
├── tour_screen.dart              Pub-tour setup, saved tours, map, and editor
├── tour_guidance.dart            Compass tour-guidance state machine and local storage
├── browser_compass_stub.dart   Non-web browser compass fallback
└── browser_compass_web.dart    Web DeviceOrientationEvent integration
```

The repository boundary allows providers such as Google Places to replace `OsmOverpassVenueRepository` without changing UI code.
Tour selection and ordering live in the independent PHP module `api/tour_planner.php`; both Flutter clients use the same `api/tours.php` service.

## Pub Tours

Open **Kocsmatúra** from the compass screen to make an automatic or manual walking tour. Automatic planning selects nearby pubs from OpenStreetMap within the chosen radius, starts with nearest-neighbour ordering, and improves the order with 2-opt. Manual tours let you search/map-select venues and reorder or remove stops. Saved tours show a route map, per-leg and total distance/time, and estimated arrival times.

Tour records are stored as JSON under `api/cache/tours/`; the PHP host must allow this directory to be created and written by the web server. The `.htaccess` rules protect those records and route `/api/tours/...` URLs to the API. Tour lists and edits are protected by a random owner token stored in that browser/app installation. A share link exposes the selected tour as read-only to anyone who has the link; there are no user accounts or database in this project.

For real pedestrian directions, set `ORS_API_KEY` in the PHP hosting environment. The API calls OpenRouteService's `foot-walking` profile without exposing the key to clients. If the key is absent, the request fails, or no route is returned, the tour remains usable with straight-line × 1.3 walking estimates and a visible warning. OpenStreetMap venue records in the current repository do not include reliable ratings or opening hours, so those filters are not shown.

The web app uses its same-origin `/api/` endpoint. Mobile builds must be configured with the deployed API URL and the public web URL used in share links:

```bash
flutter run -d android \
  --dart-define=PUBCAPTAIN_API_BASE_URL=https://example.com/api/ \
  --dart-define=PUBCAPTAIN_PUBLIC_URL=https://example.com/
```

Use the corresponding `flutter build` command and the same `--dart-define` values when producing a mobile release. See `.env.example` for the variables. Enable Apache `mod_rewrite`, keep `api/cache/` writable, and set `ORS_API_KEY` in the PHP host environment (the example file is documentation, not automatically loaded by PHP).

Tour API:

```text
GET    /api/tours
POST   /api/tours
GET    /api/tours/:id
PUT    /api/tours/:id/stops
POST   /api/tours/:id/route
DELETE /api/tours/:id
GET    /api/tours.php?resource=venues&latitude=...&longitude=...&radius=5000
```

### Compass tour guidance

After a tour is created, open it and press **TÚRA INDÍTÁSA**. The home compass switches to tour mode and points at the first stop. The behaviour is:

1. The status bar shows the tour name, the current stop (`2. ÁLLOMÁS / 5`) and a progress bar. The target pill shows the stop's name.
2. When you are within `kArrivalThresholdMeters` (15 m) of the stop, the app asks **"Megérkeztetek ide: …?"**. Arrival is never confirmed automatically. The **MEGÉRKEZTÜNK** button is always available as a manual fallback when GPS is inaccurate.
3. After you confirm, the stop is marked **Teljesítve** and the app asks **"Mehetünk a következő állomásra: …?"**. Answering "Még pihenünk" leaves the tour in a rest state until you press **INDULÁS A KÖVETKEZŐRE**.
4. Confirming the last stop ends the tour with a summary (completed stops, total time).
5. **ELŐZŐ** (back to the previous stop), **KIHAGYÁS** (skip a closed pub), **TÉRKÉP** (read-only overview map) and the close button (cancel the tour, with confirmation) cover the edge cases.

Progress is stored on the device with `shared_preferences` (no backend change). The stop list is snapshotted when the tour starts, so a half-finished tour can be resumed after a restart; at launch the app offers **Folytatás** or **Elvetés**. The state machine lives in `lib/tour_guidance.dart` (no UI) and is covered by `test/tour_guidance_test.dart`. The web heading test slider still works in tour mode, which makes desktop testing possible.

Run the Flutter checks with `flutter analyze`, `flutter test`, and `flutter build web`. Run the selector edge-case tests with `php api/tests/tour_planner_test.php`.

## Local Setup

```bash
flutter pub get
flutter run -d chrome
flutter run -d android
flutter run -d ios
```

Browser compass sensors generally require HTTPS. Localhost is treated as a secure context for development. Grant location and motion/orientation access when prompted.

## API Fair Use

Every OpenStreetMap HTTP request sends `User-Agent: PubCaptain/1.0`. City search is debounced for 700 ms and Venue data is cached locally after a single Overpass request unless the user explicitly refreshes it.

## Build Commands

```bash
flutter build web
flutter build apk
flutter build appbundle
flutter build ios
```

Web deployment must use HTTPS for browser geolocation and DeviceOrientationEvent permission in production. Upload `build/web` to hosting/FTP (for example via Cyberduck).

## Git/GitHub Workflow

```bash
git init
git add .
git commit -m "feat: scaffold PubCaptain"
git branch -M main
git remote add origin <repository-url>
git push -u origin main
```

Use Conventional Commits such as `feat:`, `fix:`, and `docs:`.

## Changelog / Feature History

- 2026-12-13 — Added cross-platform Kocsmatúra planning, shared PHP tour storage/API, 2-opt automatic ordering, editable OSM maps, share links, and optional OpenRouteService walking routes with estimate fallback.
- 2026-12-13 — Added bounded Nominatim fallback for tour venue searches when Overpass is unavailable, with results filtered to the selected radius.
- 2026-12-09 — Fixed production Web PWA iOS Safari compass permission, webkit heading support, and Overpass venue retrieval fallback.
- 2026-12-09 — Fixed Web GPS timeout handling, Overpass/Nominatim venue fallback, and production venue error reporting.
- 2026-12-09 — Fixed auto-detect browser compass startup and parallelized Overpass venue loading for faster mobile PWA results.
- 2026-12-09 — Added complete hosted PHP backend with city, reverse-geocode, venue, cache, rate-limit, health, and fallback endpoints.
- 2026-12-09 — Improved backend empty-venue handling with Overpass GET fallback, targeted pub/bar searches, health diagnostics, and uncached empty responses.
- 2026-12-09 — Added backend upstream diagnostics and fresh venue testing to identify empty OSM responses.
- 2026-12-09 — Fixed venue discovery to use live GPS coordinates and added bounded close-distance pub/bar fallback searches.
- 2026-12-09 — Reworked the compass to a fixed dial with a moving outer target dot and added aligned-heading haptic feedback.
- 2026-12-10 — Added browser vibration when the outer target dot reaches compass 0° alignment, using the Web Vibration API where supported.
- 2026-12-10 — Added automatic winter snowfall animation for December through February.
- 2026-12-10 — Corrected the 0° compass north marker to the top edge of the dial.
- 2026-12-10 — Replaced the tactical radar dial with an antique pirate brass compass, cardinal markings, and a target-bearing needle.
- 2026-12-10 — Added appearance mode menu with Pirate Compass and Modern Find My-style arrow compass; preference persists across launches.
- 2026-12-10 — Modern dark mode keeps winter snowfall; Pirate brass mode uses the antique compass face.
- 2026-12-10 — Updated Pirate appearance to warm brown/parchment backgrounds while preserving Modern matte-black snowfall.
- 2026-12-10 — Added Pirate/Modern appearance selection, persistent preferences, Apple-style dark target arrow, and mode-specific snowfall behavior.

## Hosted PHP Backend

The Web PWA uses same-origin PHP endpoints from `api/`:

```text
/api/health.php
/api/cities.php?q=szeged
/api/reverse.php?lat=46.253&lon=20.141
/api/venues.php?lat=46.253&lon=20.141&city=Szeged
```

Upload `build/web/*` to `public_html/` and upload `api/` to `public_html/api/`. Ensure `public_html/api/cache/` is writable. City cache lasts 24 hours, venue cache lasts 10 minutes, and each client IP is limited to protect upstream OpenStreetMap services. Backend venue lookup uses both Overpass mirrors, then targeted Nominatim pub/bar searches within 5 km. Empty responses are not cached and successful venue cache lasts 10 minutes.

Backend diagnostics include live Overpass/Nominatim checks, cURL availability, cache write status, and `&fresh=1` venue cache bypass testing.
