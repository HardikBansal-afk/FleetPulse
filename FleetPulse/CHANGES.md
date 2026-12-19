# FleetPulse — redesign changes

Built against the existing project (folder-synced target, so new files are picked up automatically).
Not compiled here: build in Xcode and fix anything the compiler flags (see "Check first" below).

## What changed, by request

| # | Request | Where |
|---|---------|-------|
| 1 | Animated start; staged sign-up | `Views/Welcome/IntroAnimationView.swift` (driver walks up, gets in, truck drives off; tap to skip; Reduce Motion = fade). `Views/Auth/AuthViews.swift` → `SignUpFlowView`: Company → Business type → Owner → Password → Review, with a truck moving along a road progress bar. |
| 2 | Login slides + guest | `FeatureSlidesView` on Welcome and Login. "Continue as Guest" opens a **separate in-memory demo** (`SampleData.makeGuestContainer`) — the device's real company data is never shown, and Save buttons show a "Create an account" prompt (`AppSession.guarded`, `.guestPrompt()`). |
| 3 | Pastel red / green / orange | `Shared/Theme.swift`. Pastels are used as fills; a deeper shade of each hue is used for text so it stays readable. Accent colour asset updated. |
| 4 | Red only for alerts; the rest in logs | Red (`Theme.alert`) is used only for safety holds, due/overdue services, expired papers, expired/missing licences and critical faults. Banners fire only for due/overdue. New **Logs** tab (`Views/Logs/ActivityLogView.swift`) holds upcoming-service reminders and a 90-day timeline of services, fuel, inspections, faults, trips and bills. |
| 5 | Routine maintenance over breakdown prediction | Dashboard leads with a Maintenance card (due/overdue, next 30 days, up to date, recently serviced). Fleet rows show the next service instead of the score. The Vital Score is kept but renamed "Condition Score", collapsed at the bottom of the vehicle page and last in reports. |
| 6 | Brand & model from a list, specs + maker routine | `Data/VehicleCatalog.swift` (15 Indian fleet models, each with its source URL) and `Views/Vehicles/CatalogPickerView.swift`. Picking a model fills type, fuel, payload/seats and specs; where the maker publishes a service interval (Maruti, Toyota), engine oil & filter schedules use it and are marked "Manufacturer schedule". Unlisted models: type them, and optionally ask **Apple Intelligence** (on-device) for suggested specs, which are clearly marked "confirm". |
| 7 | Vehicle-wise service history & reports | `Views/Vehicles/ServiceHistoryView.swift` → `VehicleServiceHistoryView` (component status, filterable history with expandable specs). Every report kind can be run for one vehicle (`FinancialReportView(kind:vehicle:)`), with Excel/PDF export. |
| 8 | Specification section in service records | `MaintenanceLog` gains job card, technician, labour/parts cost, oil grade & quantity, next-due km and line items (part / fluid / labour). Filled by hand or from a scanned invoice; scanned line items also tick the matching components. Shown in history and in the report's "Parts, Fluids & Labour" table. |
| 9 | Merge data coverage + last service | `ServiceSnapshotSection`: last service, next due, record coverage %, last inspection / fuel / odometer and what's missing — one card. |
| 10 | Clear SF Symbols per vehicle | `VehicleIcon`: common symbols, a family colour (orange goods, green cars, grey buses) and a badge where types share a symbol (snowflake reefer, drop tanker, bed sleeper, bolt EV, leaf CNG…). Falls back if a symbol is missing on the OS. |
| 11 | Unified font & spacing | Rounded type app-wide (`.fontDesign(.rounded)` at the root), `Theme.Space` / `Theme.Radius` / `Theme.Font` tokens in shared components and all new or reworked screens. |
| 12 | OCR automation | `Services/Scanning/`: Vision OCR (on-device) → Apple Intelligence (`FoundationModels`) structured extraction, with regex fallbacks when it's unavailable. Wired into Log Fuel, Record Service, Add Vehicle (RC/insurance), Add Document, and **Quick Scan** (Fleet tab & Dashboard), which classifies the scan, matches the vehicle by registration number and opens the right form prefilled. Camera permission text added to build settings. |

## Check first when you build
- **FoundationModels `@Generable` structs** (`FleetIntelligence.swift`): written to the iOS 26 API; if your SDK's macro differs, adjust there. The app works without it (patterns fallback).
- **SF Symbol direction** in the intro: if the truck appears to reverse, set `truckFacesRight = false` in `IntroAnimationView`.
- **Swift 6 language mode**: the project is on Swift 5 mode; switching to 6 may raise Sendable warnings to errors in `ScanComponents.swift` / `TextRecognizer.swift`.
- **Data migration**: new model properties all have defaults, so existing stores migrate lightweight.

## Not done (out of scope for this pass)
- Crew licence scanning.
- The earlier review's bug list (odometer estimates on trip completion, fault merge, etc.) — left as-is by request.
- Tests: new `ScanPatternTests` were added to `FleetPulseTests/HealthEngineTests.swift`; the test target still needs adding in Xcode.

## Round 2 (10 Dec)

| # | Request | Change |
|---|---------|--------|
| 1 | Subtle safety-hold notice | Dashboard: one slim pill ("UK07CA4521 on safety hold · don't dispatch ›"); several held vehicles open a menu. Vehicle page: one compact row with an (i) for details and a small **Clear** button, instead of the large red block. |
| 2 | Vehicle page order & less text | Order: hold → vehicle card → **Document Vault** → Service History → **Quick Actions** (Inspect / Fault / Fuel / Odometer in one card) → Service & Records → faults → specs → compliance → finances → records → condition → **Upcoming Services (last, collapsed; tap to expand)**. Footers replaced by (i) buttons (`InfoButton`, `InfoHeader` in `Theme.swift`). Report links collapsed into one "Reports for this vehicle" row. Missing-records list moved behind an (i). |
| 3 | (i) on Source in Edit Schedule | Explains Manufacturer / Suggested / Custom. Picker shows short names. |
| 4 | Decluttered Fleet & Crew rows | Status shown as an icon only. Service warning appears only when due/overdue or **under 1,000 km** away. Paper/document issues are a single icon. Crew rows: name, role, availability icon; licence line only when missing, expired or expiring within 30 days. |
| 5 | Logs per vehicle, crew, trip | Logs tab removed. "View Log" is in the "…" menu of a vehicle and a trip, the "…" menu when editing a crew member, and the long-press menu on a crew row. Each log can be exported as CSV. |
| 6 | One-way approval | Bill approval is a checkbox with a confirmation; once ticked it can't be unchecked. |

## Round 3 (10 Dec)

| # | Request | Change |
|---|---------|--------|
| 1 | Crew profile card | `Views/Crew/CrewDetailView.swift`: tapping a crew member opens a read-only profile (photo, role, availability, tap-to-call, details, licence validity, documents, current and recent trips). "…" menu: Edit Profile, View Log. Long-press on a row still offers both. |
| 2 | Explain the symbols | `Shared/SymbolLegendView.swift`: "What the Icons Mean" key (colours, vehicle status, vehicle warnings, service status, crew, bills, vehicle icon tiles and badges), built from the same enums the screens use. Opened from the **?** button on Fleet and Crew, and from a one-time hint at the top of both lists. The red octagon is now used only for safety holds; overdue services use a clock-with-warning icon. |
| 3 | Lighter maintenance card, above the chart | Three counts (Due now / Coming up / On track) and the next two services, one line each. Tap a line to record that service. Moved to directly above Earnings vs Spend. |
| 4 | Less dashboard clutter | Removed the fleet status strip and the condition-score card (still on each vehicle page and in the Service & Maintenance report). Demo notice is one slim line. Chart is bars only and shorter, with its note behind an (i). Vehicle P&L shows the top 3 in one card with "See all". Quick Scan moved to the toolbar. |

## Round 4 (10 Dec)
- Dashboard: "Top Vehicles by Profit" is back to a **Vehicle-wise P&L** comparison, restyled for the new dashboard. One card ranks vehicles by profit; each row shows profit or loss, earnings vs spend bars on a shared fleet-wide scale, and Earned / Maintenance / Trip bills figures. The top 5 show on the dashboard; "See all" lists every vehicle.
- Dashboard: Quick Scan moved out of the top bar into a **Quick Actions** row at the top of the dashboard — a large green Quick Scan card, plus New Trip and Add Vehicle tiles.
- **Dark mode:** Appearance setting (Match iPhone / Light / Dark) in the account menu at the top left of every tab, saved on the device and applied app-wide (`AppearanceMode` in `Theme.swift`, applied in `FleetPulseApp`). The accent green is now the same in both modes so white text on buttons stays readable in dark mode.
- **Dark mode fix:** the appearance setting is now applied to the app window directly (`AppearanceMode.apply`, called from `RootView` whenever the setting changes) instead of from the `App` struct, which didn't redraw when it changed.

## Round 5 (10 Dec)
- **Automatic trip distance** (`Services/Locations/RouteDistance.swift`): once origin and destination are filled in, New Trip finds both places with Apple Maps (biased to India) and fills in the driving distance, showing e.g. "245 km by road (Apple Maps) · about 5 h 10 min drive". Typing your own distance stops auto-fill; "Use map distance" restores it. If no road route is found (e.g. offline), it uses the bundled city coordinates and shows a clearly labelled straight-line distance to check. A city button next to each field picks from the city list.
- **State → City at sign-up:** the company step now requires a State/UT and then a City, each from a searchable list. Stored as `Organization.state` and `city`.
- **City data:** `Data/IndiaLocations.json` — 36 states/UTs and 4,326 cities with coordinates, from countries-states-cities-database (github.com/dr5hn/countries-states-cities-database), ODbL 1.0, retrieved 10 Dec 2026. ODbL requires attribution; keep this credit (e.g. in an About screen) if you publish the app.
- **Scan fix:** registration numbers with a space inside the letter series (e.g. Delhi "DL1L AB 6650") are now recognised, so Quick Scan matches those vehicles.

## Round 6 (10 Dec): separate driver app + QR sign-in

See `../SETUP-DRIVER-APPS.md` for setup and testing.

- **Built-in driver mode removed.** `AppRole`, the Mode picker and `Views/DriverPortal/` are gone. The owner's bill form moved to `Views/Trips/ExpenseFormView.swift`. The account menu now has **Driver Apps & Sync**.
- **Cloud sync (Supabase)**, in `Services/Cloud/`:
  - `CloudConfig.swift`: paste the project URL, publishable key and driver website address here.
  - `SupabaseREST.swift`: a small URLSession client (no packages), error messages, and the Keychain for the sign-in token.
  - `CloudSync.swift`: owner sign-in/up and token refresh. Each sync pulls driver updates, then pushes drivers, vehicles and trips. It also creates invites, lists devices, signs drivers out everywhere, and can delete the cloud copy. It runs every 60 s while the app is open (`ManagerTabView`) and never in guest mode.
  - `SubmissionImporter.swift`: records driver updates through the existing managers (`FuelManager`, `InspectionManager`, `FaultManager`, `OdometerManager`, `Trip.transition`). Updates are marked *Driver Entered*, and bills arrive unapproved.
- **QR sign-in:**
  - `Shared/QRCodeImage.swift` draws the QR on the device with Core Image.
  - `Views/Cloud/DriverAccessViews.swift` adds the *Driver App Access* section to each driver's profile: Show Sign-in QR, devices, Sign Out of All Phones.
  - `Views/Cloud/CloudSettingsView.swift` is the *Driver Apps & Sync* screen.
- `Trip.transition(to:at:odometer:recordedBy:)` takes the driver's real odometer and time. Without an odometer it still adds the planned distance as an estimate.
