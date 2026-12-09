# GitHub Copilot Repository Instructions

When modifying PubCaptain, Copilot MUST:

1. Update `README.md` in the exact same turn/commit whenever any feature is added, modified, or removed.
2. Update the `README.md` Features list and Changelog / Feature History section together.
3. Update `CHECKLIST.md` in the same turn/commit whenever implementation status changes.
4. Mark completed implementation items with `[x]` and leave manual device/build/Git tasks with `[ ]` until independently verified.
5. Preserve the PubCaptain branding, package name `pub_captain`, and HTTP User-Agent `PubCaptain/1.0`.
6. Preserve repository abstraction and do not couple UI code directly to a paid venue provider or hard-code vendor-specific dependencies.
7. Preserve 700 ms city-search debouncing, a 25-second Overpass timeout, a 5 km query radius, and cached/single-fetch venue behavior.
8. Preserve location/compass permission gates and mobile haptic guards.
9. End every response with a clean Conventional Commit suggestion, for example `feat: add pub compass HUD and update README`.
