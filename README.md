# PocketDock — macOS Menu Bar Hub

Native macOS Menu Bar (`MenuBarExtra`) productivity & personal hub built with SwiftUI. Toggle and reorder the modules you use in one frosted-glass popover, with native Apple Calendar, Reminders, Contacts, Notes, and UserNotifications integrations.

## Features & Modules
- **Orders:** Automatic Gmail order & shipping sync (OAuth 2.0 PKCE + Keychain), live courier tracking (BlueDart, Shadowfax, Delhivery, UPS, FedEx, DHL via Ship24), Amazon.in milestone emails, and inline manual edits locked against auto-sync overwrites.
- **Notes:** Quick notes inside PocketDock with one-click send to **Apple Notes**.
- **Reminders:** Syncs with **Apple Reminders** plus local reminders.
- **Meetings:** Reads **Apple Calendar** for upcoming meetings and 5-minute alerts.
- **Birthdays:** Reads **Apple Contacts** birthdays and local entries for upcoming celebration alerts.
- **Wellness (Water, Medicine, Stand-Up):**
  - Custom hydration goals (mL per serving & daily goal), medicine schedules, and stand-up movement reminders.
  - Full **24-hour & overnight schedule support** (e.g. waking at `11:00 AM` and staying active until `3:00 AM`).
  - **Active weekdays selector** (`M T W T F S S` + `Mon–Fri` / `All` presets).
- **Cycle Tracker:** Strictly local menstrual cycle logging and prediction (rolling 6-cycle average, backward luteal ovulation estimate, fertile window, variability detection, and non-contraceptive disclaimer) stored in `hub.json` with `0600` file permissions.
- **macOS Desktop & Notification Center Widgets:**
  - **PocketDock Overview** (`Small`, `Medium`, `Large`): Bento dashboard of active deliveries, hydration ring, stand-up/tasks, and cycle status.
  - **PocketDock Deliveries** (`Small`, `Medium`): Active parcel cards with courier badge and live ETA.
  - **PocketDock Wellness** (`Small`, `Medium`): Hydration ring (`mL` goal), stand-up counter, and medicine progress.
  - **PocketDock Cycle & Focus** (`Small`, `Medium`): Discreet cycle day/phase card plus open reminders and quick notes.

---

## Project Structure
- `Sources/PocketDockCore/` — Core models, SQLite (`sqlite3`) order store, `PockerHubStore` (`hub.json`), `CycleTracker`, Gmail OAuth + incremental `historyId` sync, 3-stage order extractor, Ship24 courier tracker, and Apple EventKit/Contacts/Notes/UserNotifications integrations.
- `Sources/PocketDockApp/` — SwiftUI `MenuBarExtra` app (`PocketDockApp`), module switcher, drag/reorder settings, and `⌘K` search.
- `Sources/PocketDockWidgets/` — WidgetKit extension (`PocketDockWidgets.appex`) providing 4 macOS desktop & Notification Center widgets.
- `Sources/PocketDockVerify/` — Verification suite (`swift run PocketDockVerify`).
- `scripts/install_app.sh` — Release build, bundle packaging, code signing, and `/Applications/PocketDock.app` installer.
- `.github/workflows/release.yml` — GitHub Actions CI (`PocketDockVerify` + universal `PocketDock-macOS-Universal.zip` release).

---

## Setup on a New Device (macOS 14+)

### 1. Prerequisites & Clone
Ensure Xcode Command Line Tools (Swift 6.0+) are installed, then clone the repository:
```bash
xcode-select --install   # skip if already installed
git clone git@github.com:navneetsn18/pocketdock.git
cd pocketdock
```

### 2. Create a Local Code-Signing Certificate (Prevents Re-Prompting Permissions)
Without a consistent signing certificate, ad-hoc builds (`--sign -`) change their binary hash on every rebuild, causing macOS to re-prompt for Calendar, Reminders, Contacts, Notes, and Notification permissions after every update.

1. Open **Keychain Access**:
   - In Finder press `Cmd + Shift + G` and go to `/System/Library/CoreServices/Applications/Keychain Access.app` (on newer macOS versions Apple moved it out of Utilities), **or** run:
     ```bash
     open "/System/Library/CoreServices/Applications/Keychain Access.app"
     ```
2. In the menu bar, click **Keychain Access → Certificate Assistant → Create a Certificate…**
3. Enter:
   - **Name:** `PocketDock Signing`
   - **Identity Type:** `Self Signed Root`
   - **Certificate Type:** `Code Signing`
4. Click **Create**.
5. In the **login** keychain, double-click **`PocketDock Signing`** → expand **Trust** → set **Code Signing** to **Always Trust**.
6. Verify macOS sees it:
   ```bash
   security find-identity -v -p codesigning
   ```

`scripts/install_app.sh` automatically detects `"PocketDock Signing"` (or a custom `CODESIGN_IDENTITY` env var) when packaging `PocketDock.app`.

### 3. Verify, Build, & Install (`/Applications/PocketDock.app`)
```bash
swift run PocketDockVerify
./scripts/install_app.sh
```
This runs all verification suites, builds `PocketDockApp` in release mode, packages and signs `PocketDock.app`, installs it to `/Applications/PocketDock.app`, and launches it.

### 4. Gmail OAuth & Optional Integrations
1. Create a **Desktop App** OAuth 2.0 Client ID in [Google Cloud Console](https://console.cloud.google.com/) with the `gmail.readonly` scope.
2. Set the OAuth consent screen publishing status to **In Production** (for personal use, click *Advanced → Go to app* once during sign-in) so refresh tokens do not expire every 7 days.
3. Open **Settings (⚙)** in the PocketDock menu bar popover, paste your Client ID, and click **Connect Gmail**.
4. *(Optional)* Add a free [Ship24](https://www.ship24.com/) API key in Settings for live BlueDart / Shadowfax / Delhivery transit polling, and run `ollama serve` with `llama3.2:3b` for local LLM parsing of unstructured indie store emails.

---

## Quick Dev Run
```bash
swift run PocketDockVerify
swift run PocketDockApp
```

## Data Storage & Privacy
- Hub data (modules, notes, wellness, birthdays, local reminders, cycle logs) is stored locally at `~/Library/Application Support/PocketDock/hub.json` (`0600` permissions).
- Orders are stored locally in SQLite under `~/Library/Application Support/PocketDock/`.
- OAuth tokens and API keys are stored in the macOS Keychain.

## GitHub Actions Auto-Build & Release
Every push to `main` runs `swift run PocketDockVerify` and builds a universal (`arm64` + `x86_64`) `PocketDock-macOS-Universal.zip` artifact via [release.yml](.github/workflows/release.yml).

To publish a downloadable release on GitHub:
```bash
git tag v2.2.0
git push origin main --tags
```
*(Note: Unsigned/ad-hoc downloaded GitHub Release builds require right-click → **Open** on first launch, or `xattr -cr /Applications/PocketDock.app`.)*
