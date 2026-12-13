# PubCaptain Project Status

## Implemented Features

- [x] PubCaptain app name and tactical navigation branding
- [x] Dark matte-black, charcoal, white, and burnt-orange Material 3 theme
- [x] Responsive 430 px web/mobile frame
- [x] City search with 700 ms debounce
- [x] Nominatim city autocomplete and reverse geocoding
- [x] Quick-select cities
- [x] Mandatory location permission flow
- [x] Browser DeviceOrientationEvent listener
- [x] Native flutter_device_compass integration
- [x] Desktop web heading slider
- [x] VenueRepository abstraction
- [x] OSM Overpass pub/bar retrieval with timeout and 5 km radius
- [x] Cached venues and explicit refresh
- [x] Local distance sorting and bearing calculations
- [x] Searchable draggable venue bottom sheet
- [x] Antique pirate-style brass compass face with cardinal markings
- [x] Heading, bearing, unit, and distance telemetry
- [x] 15 m / 50 ft arrival detection
- [x] Haptic arrival and selection feedback guards
- [x] Android, iOS, and Web configuration files
- [x] PWA manifest
- [x] README and Copilot automation documentation
- [x] iOS Safari webkitCompassHeading and Android Chrome alpha heading handling
- [x] Browser-compatible Overpass GET requests with fallback hosts
- [x] 12-second Web GPS resolution timeout and actionable location failures
- [x] Overpass plus Nominatim fallback venue discovery
- [x] Auto-detect city browser compass permission and heading startup
- [x] Parallel Overpass mirror lookup with bounded latency
- [x] PHP backend city autocomplete endpoint
- [x] PHP backend reverse geocoding endpoint
- [x] PHP backend venue endpoint with cache and rate limiting
- [x] Flutter Web backend repository integration
- [x] Backend targeted pub/bar fallback and uncached empty results
- [x] PHP health diagnostics for cURL, cache, and mbstring
- [x] Backend health endpoint live Overpass/Nominatim diagnostics
- [x] Venue cache-bypass parameter for fresh testing
- [x] Live GPS-centered 5 km venue discovery
- [x] Close-distance Nominatim pub/bar bounded fallback
- [x] Automatic winter-season snowfall animation
- [x] Pirate/Modern appearance mode selector
- [x] Persisted appearance preference
- [x] Modern dark Apple-style target arrow compass
- [x] Modern-only winter snowfall mode
- [x] Pirate warm brown/parchment background theme
- [x] Kocsmatúra screen on Flutter Web, Android, and iOS
- [x] Automatic nearest-neighbour pub selection with 2-opt refinement and insufficient-results errors
- [x] Manual pub search/map selection, stop removal, and drag reordering
- [x] Shared PHP tour API with owner-token writes and JSON-file persistence
- [x] Tour venue lookup falls back to bounded Nominatim results when Overpass is unavailable
- [x] Optional OpenRouteService walking routes and labelled estimate fallback
- [x] Interactive OSM tour map, leg/total stats, and estimated arrival times
- [x] Read-only tour share links and saved tour management
- [x] PHP selector edge-case test cases added

## Git & GitHub Setup

- [x] Run `git init`
- [x] Publish repository to GitHub via VS Code Source Control
- [x] Create initial Conventional Commit
- [x] Commit each feature milestone with `feat:`, `fix:`, or `docs:`
- [x] Push repository and verify remote

## Configuration & Setup

- [x] Android fine/coarse location and internet permissions
- [x] iOS location and motion usage descriptions
- [ ] Add final custom PubCaptain app launcher icon assets
- [ ] Configure signing in Android/iOS project settings

## Device & HTTPS Testing

- [ ] Physical iOS magnetometer and compass testing
- [ ] Physical Android magnetometer and compass testing
- [ ] iOS Safari DeviceOrientationEvent permission testing over HTTPS
- [ ] Android Chrome sensor testing
- [ ] GPS accuracy and arrival testing outdoors
- [ ] PWA install testing on HTTPS hosting

## Build & Deployment

- [x] Run `flutter analyze` and fix remaining diagnostics
- [x] Run `flutter test`
- [x] Run `flutter build web`
- [ ] Upload `build/web` via FTP/Cyberduck
- [ ] Build Android APK
- [ ] Build Android App Bundle
- [ ] Archive iOS application in Xcode
- [ ] Configure production app store listings
- [ ] Deploy `api/` beside `build/web` on HTTPS hosting

## Pub Tour Release Follow-up

- [x] Run PHP planner tests and local API lifecycle checks on PHP 8.2
- [ ] Set `ORS_API_KEY` in the PHP host environment and confirm real walking directions; estimates work without it
- [ ] Configure `PUBCAPTAIN_API_BASE_URL` and `PUBCAPTAIN_PUBLIC_URL` for mobile release builds
- [ ] Confirm PHP host has Apache `mod_rewrite` enabled and can write `api/cache/tours/`
- [ ] Test tour creation, edit, delete, and shared read-only links on a deployed PHP host
- [ ] Test the new flow on physical Android and iOS devices
- [x] Push `feature/pub-tour` and open a PR against `main`
