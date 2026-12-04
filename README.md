# Parcel — macOS Menu Bar & Widget Delivery Tracker

Native macOS Menu Bar (`MenuBarExtra`) + `WidgetKit` app that automatically reads order and shipping updates from Gmail, polls live courier status (BlueDart, Shadowfax, Delhivery, UPS, FedEx, DHL via Ship24), handles Amazon.in milestone emails + tracking links, and supports inline manual edits locked against auto-sync overwrites.

## Project Structure
- `Sources/ParcelCore/` — SQLite (`sqlite3`) store with field-level manual locks, Gmail OAuth 2.0 PKCE + Keychain, incremental `historyId` sync, 3-stage hybrid extractor (Schema.org + Courier AWB Regex + local Ollama fallback), and Ship24 carrier tracker.
- `Sources/ParcelApp/` — Frosted glass SwiftUI `MenuBarExtra` popover (Dark & Light mode), 3-tile Bento KPI strip, tree-style expandable order rows, inline editor, and `⌘K` search.
- `WidgetExtension/` — `WidgetKit` (`systemSmall` & `systemMedium`) desktop widget source sharing the SQLite App Group (`group.com.parcel.tracker`).
- `Tests/ParcelCoreTests/` — Swift Testing suite for manual locks, Gmail thread grouping, Schema.org/courier extraction, and Ship24 parsing.

## Install on Your Mac (`/Applications/Parcel.app`)
```bash
./scripts/install_app.sh
```
This builds `Parcel` in release mode, packages `Parcel.app` (menu-bar-only `LSUIElement`, notifications enabled), installs it into `/Applications/Parcel.app`, and launches it.

## GitHub Actions Auto-Build & Release
Every push to `main` runs `swift run ParcelVerify` and builds a universal (`arm64` + `x86_64`) `Parcel-macOS-Universal.zip` artifact via [release.yml](.github/workflows/release.yml).

To publish a downloadable release on GitHub:
```bash
git tag v1.0.0
git push origin main --tags
```
GitHub Actions will automatically attach `Parcel-macOS-Universal.zip` to the GitHub Release.
*(Note: Downloaded unsigned macOS apps require right-click → **Open** on first launch, or `xattr -cr /Applications/Parcel.app`.)*

## Quick Dev Run
```bash
swift run ParcelVerify
swift run ParcelApp
```

## Gmail OAuth Setup (Important)
1. Create a **Desktop App** OAuth 2.0 Client ID in [Google Cloud Console](https://console.cloud.google.com/) with the `gmail.readonly` scope.
2. Set the OAuth consent screen publishing status to **In Production** (for personal use, click *Advanced → Go to app* once during sign-in) so refresh tokens do not expire every 7 days.
3. Open **Settings (⚙)** in the Parcel menu bar popover, paste your Client ID, and click **Connect Gmail**.
4. *(Optional)* Add a free [Ship24](https://www.ship24.com/) API key in Settings for live BlueDart / Shadowfax / Delhivery transit polling, and run `ollama serve` with `llama3.2:3b` for local LLM parsing of unstructured indie store emails.
