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

## Architecture

```text
lib/
├── main.dart                   App state, onboarding, compass UI, bottom sheet
├── models.dart                 PubCity and PubVenue domain models
├── venue_repository.dart       Abstract VenueRepository interface
├── osm_repository.dart         Nominatim + Overpass implementation
├── browser_compass_stub.dart   Non-web browser compass fallback
└── browser_compass_web.dart    Web DeviceOrientationEvent integration
```

The repository boundary allows providers such as Google Places to replace `OsmOverpassVenueRepository` without changing UI code.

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
