# FleetPulse

Fleet management for small fleet owners in India: one app for the **owner**, and a separate app and website for **drivers** (like Rapido and Rapido Captain).

| Part | What it is | Tech | Folder |
|---|---|---|---|
| **FleetPulse** | Owner app: vehicles, maintenance, trips, crew, money, reports | Swift, SwiftUI, SwiftData, Vision, FoundationModels, MapKit | [`FleetPulse/`](FleetPulse) |
| **FleetPulse Driver** | Driver iPhone app: trips, fuel, bills, inspections, problems | Swift, SwiftUI, AVFoundation | [`FleetPulseDriver/`](FleetPulseDriver) |
| **Driver website** | Same driver features for Android / any browser, opened by QR | HTML, CSS, JavaScript (no libraries) | [`driver-web/`](driver-web) |
| **Backend** | Database, owner sign-in, secure driver functions | Supabase (PostgreSQL, Row Level Security) | [`backend/`](backend) |

```
 Owner iPhone (FleetPulse)                 Supabase                         Drivers
 SwiftData = main copy     ── push ──▶  drivers, vehicles, trips  ◀── read ──  iPhone app / website
 imports driver updates    ◀── pull ──  driver submissions        ◀── send ── fuel, bills, checks
 "Show Sign-in QR"         ── invite ─▶ one-time code (48 h)       ◀── scan ── QR → session (90 days)
```

## Key features

**Owner app**
- Dashboard: profit & loss per vehicle, earnings vs spend, maintenance due, safety alerts
- Vehicle catalogue of Indian models with the maker's service schedule; Apple Intelligence suggests specs for other models
- Maintenance, fuel, inspections, faults, document vault, and a **safety hold** that stops unsafe vehicles from being dispatched
- Trips with automatic map distance, crew assignment, and one-way bill approval (audit trail)
- **On-device OCR** for fuel receipts, service invoices and vehicle papers (Vision + Apple Intelligence, with pattern-matching fallback)
- Reports, activity logs with CSV export, guest demo mode, dark mode
- Driver access: one-time sign-in QR, list of signed-in phones, sign out everywhere

**Driver app and website**
- QR sign-in (no password, no SMS)
- Start and complete trips with odometer readings
- Log fuel and bills with photos, daily inspection, report a problem, update odometer
- History showing what the owner has received

## Project structure

```
FleetPulse/
  FleetPulse/
    App/            App entry, root navigation, tabs
    Models/         SwiftData models (Vehicle, Trip, CrewMember, …)
    Services/       Health engine, scanning (OCR), reports, locations, cloud sync
    Views/          Screens by area: Dashboard, Vehicles, Trips, Crew, Cloud, …
    Shared/         Theme, shared components, QR code
    Data/           Vehicle catalogue, India states & cities, sample data
FleetPulseDriver/
  FleetPulseDriver/
    App/  Services/  Views/
driver-web/         index.html, app.js, styles.css, config.js
backend/            fleetpulse-supabase.sql (tables, security policies, functions)
```

## Running it

See **[SETUP-DRIVER-APPS.md](SETUP-DRIVER-APPS.md)** for the full steps. In short:

1. Create a free Supabase project and run `backend/fleetpulse-supabase.sql` in its SQL Editor.
2. Put the Project URL and **publishable** key in `CloudConfig.swift`, `DriverConfig.swift` and `driver-web/config.js`.
3. Host `driver-web/` (Netlify or GitHub Pages) and put its address in `CloudConfig.swift` → `driverPortalURL`.
4. Open each `.xcodeproj` in Xcode and run on a simulator or iPhone.

The owner app also works fully offline without steps 1–3; only the driver apps need the cloud.

## Security design

- Row Level Security on every table: an owner can reach only their own company's data.
- Drivers never query tables directly; they call checked database functions that allow only their own trips and vehicles.
- Sign-in QR codes work once and expire in 48 hours; only SHA-256 hashes of tokens are stored; owners can revoke a driver's access on every phone.
- Server-side checks: odometer can't go backwards, photos must be real JPEG/PNG under ~2 MB, rate limit of 60 entries per hour per driver.
- Receipt photos are deleted from the cloud after the owner's app downloads them.
- Only the Supabase **publishable** key is used in the apps (it is designed to be public). No secret keys are in this repository.

## Testing

- `FleetPulse/FleetPulseTests/` – unit tests for the health engine and OCR patterns.
- The backend SQL and the driver website were tested end to end against PostgreSQL 16 (owner isolation, one-time invites, odometer rules, safety hold, sign-out).
