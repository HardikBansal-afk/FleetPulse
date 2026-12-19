# FleetPulse Driver: setup guide

FleetPulse is now split into two apps, much as Rapido has one app for riders and another (Rapido Captain) for drivers:

| Who | What they use | Folder |
|---|---|---|
| Owner | **FleetPulse** (iPhone). The built-in driver mode is gone. | `FleetPulse/` |
| Driver with an iPhone | **FleetPulse Driver** (iPhone app) | `FleetPulseDriver/` |
| Driver with Android (or any phone) | **Driver website**, opened by scanning a QR | `driver-web/` |
| All three | A free Supabase project (database + owner sign-in) | `backend/fleetpulse-supabase.sql` |

```
 Owner's iPhone (FleetPulse)                Supabase (free)                  Drivers
 ─────────────────────────────              ───────────────                  ───────
 SwiftData = main copy      ── push ──▶   drivers, vehicles, trips  ◀── read ──  iPhone app / website
 imports driver updates     ◀── pull ──   driver_submissions (+photo) ◀── send ── fuel, bills, checks…
 "Show Sign-in QR"          ── invite ─▶  one-time code (48 h)       ◀── scan ── QR → device session (90 days)
```

---

## 1. Create the backend (about 10 minutes)

1. Sign up at supabase.com and create a **new project** on the Free plan. Choose the Mumbai (ap-south-1) region if it's offered; it's closest to drivers in India.
2. Open **SQL Editor → New query**, paste all of `backend/fleetpulse-supabase.sql`, and click **Run**. You can safely run it again later.
3. Open **Authentication → Sign In / Providers → Email**:
   - For a class demo you can turn **Confirm email** off, so the owner account works straight away.
   - If you leave it on, the app asks you to open the confirmation email and then tap **Sign In**.
4. Open **Project Settings → API Keys** and copy:
   - the **Project URL** (`https://xxxx.supabase.co`)
   - the **Publishable key** (`sb_publishable_…`). The older **anon** key also works.

> ⚠️ **Only the publishable (anon) key goes into the apps and the website.** It is meant to be public: on its own it can't read or change any table. **Never** put the **secret / service_role** key in any app, website, screenshot or chat.

**Free-plan note:** Supabase pauses free projects after about a week with little database activity. You can resume a paused project from the dashboard. Before a demo or viva, open the owner app once so it syncs.

## 2. Put the driver website online (GitHub Pages, free)

1. In `driver-web/config.js`, fill in `projectURL` and `publishableKey`.
2. Create a **public** GitHub repository named `fleetpulse-driver` and upload the four files in `driver-web/` (`index.html`, `app.js`, `styles.css`, `config.js`).
3. In the repository, go to **Settings → Pages → Build and deployment**. Set Source to **Deploy from a branch**, pick `main` and `/ (root)`, then **Save**.
4. After a minute the site is live at `https://YOUR-GITHUB-NAME.github.io/fleetpulse-driver/`.

The sign-in code travels after `#` in the link. Browsers don't send that part to GitHub, so it never appears in their logs. The site also removes the code from the address bar as soon as it reads it.

## 3. Configure the two iPhone apps

| File | What to fill in |
|---|---|
| `FleetPulse/FleetPulse/Services/Cloud/CloudConfig.swift` | `projectURL`, `publishableKey`, `driverPortalURL` (the GitHub Pages address from step 2) |
| `FleetPulseDriver/FleetPulseDriver/Services/DriverConfig.swift` | `projectURL`, `publishableKey` |

Open `FleetPulseDriver/FleetPulseDriver.xcodeproj` in Xcode. Choose your team under **Signing & Capabilities**, then run it on a second iPhone (or the Simulator). Use the same free-Apple-ID steps as for FleetPulse.

> **If Xcode won't open the driver project:** choose File → New → Project → iOS App, name it `FleetPulseDriver`, and delete its `ContentView.swift` and `…App.swift`. Drag in the folders `App`, `Services`, `Views` and `Assets.xcassets` from `FleetPulseDriver/FleetPulseDriver/`. In Build Settings, set **Info.plist File** to `FleetPulseDriver-Info.plist` (copy that file next to the project) and add a Camera usage description.

## 4. Try the whole flow

1. **Owner app:** account menu (person icon) → **Driver Apps & Sync** → **Create Cloud Account**. Use a password different from your Mac or Apple ID password.
2. Sync starts by itself. Make sure a trip is booked with a driver and a vehicle.
3. **Crew → open a driver → Driver App Access → Show Sign-in QR.**
4. **Android phone:** scan the QR with the camera or Google Lens, then tap **Continue in this browser**.
   **iPhone:** open **FP Driver**, then tap **Scan Sign-in QR**.
5. On the driver side, **Start Trip** (enter the odometer), then send fuel with a photo, a toll bill and an inspection.
6. Within a minute the owner app has them:
   - the trip shows *Ongoing*
   - the bill is waiting for your tick
   - the fuel log, odometer and Vital Score are updated
   - a serious brake finding places a safety hold
7. Sign the driver out with **Sign Out of All Phones**. Their next refresh shows the signed-out screen.

---

## How the security works

- **Row Level Security on every table.** The owner signs in with Supabase Auth (email + password) and can reach only their own company's rows. The publishable key alone can't read any table.
- **Drivers never touch tables.** They call nine `driver_*` database functions. Each one checks the session token and allows only the driver's own trips and vehicles.
- **Invite and session tokens** are 64 random hex characters (244 bits).
  - Only their **SHA-256 hashes** are stored.
  - An invite works **once** and expires in **48 hours**.
  - A session lasts **90 days**, and the owner can cancel it at any time.
- **Server-side checks:**
  - The odometer can't go backwards. A jump of more than 20,000 km is rejected as a likely typo.
  - Photos must be real JPEG/PNG files under about 2 MB.
  - A driver can send at most 60 entries per hour.
  - A trip's status can't move backwards (booked → ongoing → completed).
- **Safety rules match the owner app.** A serious brake, steering or tyre finding, or a critical problem report, puts the vehicle on hold at once. Drivers can't start a trip in a held vehicle.
- **Photos are short-lived.** They stay in the cloud only until the owner app downloads them, then they are deleted. Imported updates older than 30 days are cleared automatically.
- **The owner can wipe everything.** **Delete Cloud Copy** removes all of the company's cloud data. Nothing on the iPhone is touched.

## What was tested, and what wasn't

- ✅ The SQL ran twice on PostgreSQL 16 with stand-ins for Supabase's `auth` schema and roles. The tests covered:
  - owner isolation (owner B can't see or overwrite owner A's rows)
  - anonymous access refused
  - invite reuse refused
  - odometer checks
  - the safety hold
  - trips not moving backwards
  - sign-out everywhere
- ✅ The **driver website** was tested in an Android-sized Chromium against that database: join, start trip, fuel with photo, bill, inspection → hold, history, sign-out, invite reuse. No console or Content-Security-Policy errors.
- ⚠️ The two **Swift apps were not compiled** (there's no Xcode here). Every file passes a syntax check and an import check. Expect possibly a few compiler fixes on your Mac; send me the errors.
- ⚠️ The project wasn't run against a live Supabase project. Hosted Supabase may differ slightly from the local stand-in (for example in email-confirmation settings).

## Ideas for next steps (good viva discussion points)

- **Offline queue** in the driver app/website, so entries made with no signal are sent later. Right now the driver sees "No signal. Nothing was sent" and the form stays open.
- **Push notifications** to drivers when a trip is booked (needs an Apple developer account and Firebase Cloud Messaging or APNs).
- **Show bill approval** back to the driver. Today they see *Received by owner*, not *Approved*.
- **Realtime** (Supabase Realtime) instead of polling every 60 seconds.
