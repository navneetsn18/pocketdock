# Parcel — End-to-End macOS & Backend Implementation Plan

## Goal
Build a native macOS Menu Bar + WidgetKit app (`Parcel`) that automatically syncs order and shipping emails from Gmail, extracts order/tracking details for any merchant (including random web shops, Amazon.in, BlueDart, Shadowfax, Delhivery), polls live courier status, and supports inline manual edits that never get overwritten.

## Architecture Overview
- **macOS App & Widget (`SwiftUI` + `AppKit` + `WidgetKit`):**
  - `MenuBarExtra` popover (`412px` frosted glass using `.ultraThinMaterial`, Dark & Light mode) matching the [Figma spec](https://www.figma.com/design/Ms8XexeGq5u0fyjOS4ZThc).
  - `WidgetKit` extension (`systemSmall` + `systemMedium`) reading the shared SQLite database via a macOS **App Group** (`group.com.parcel.tracker`).
- **Local Backend Engine (Swift `URLSession` + `GRDB.swift` SQLite, or local Python/Node sidecar if preferred for LLM/NLP):**
  - Recommended: **Pure Swift + SQLite (`GRDB`)** inside the macOS app (zero background daemon setup, native macOS Keychain for OAuth tokens, native `UserNotifications` for "Out for Delivery" alerts, and optional local Ollama / Gemini API call for unstructured emails).
- **Data Model (`orders` + `order_emails` + `tracking_events`):**
  - `orders`: `id`, `item_name`, `merchant`, `order_number`, `status` (`ordered | in_transit | out_for_delivery | delivered | needs_review`), `carrier`, `tracking_number`, `tracking_url`, `eta_text`, `locked_fields` (JSON array of manually edited keys e.g. `["item_name", "tracking_number"]`), `confidence`, `updated_at`.
  - `order_emails`: `gmail_message_id` (PK), `gmail_thread_id`, `order_id` (FK), `subject`, `sender`, `received_at`, `extracted_stage`.
  - `sync_state`: `gmail_history_id`, `last_synced_at`.

## Tasks
- [ ] Task 1: **Xcode Project & App Group Setup** — Create macOS SwiftUI app target (`LSUIElement = YES` menu bar app) + `WidgetExtension` target sharing `group.com.parcel.tracker` container → Verify: App launches with top bar icon + `3` badge and renders empty Dark/Light glass popover.
- [ ] Task 2: **SQLite Schema & Manual-Lock Store (`GRDB`)** — Create `OrderStore.swift` with `orders`, `order_emails`, `sync_state` tables and `upsertOrder(patch, source: .auto | .manual)` that skips any field in `locked_fields` when `source == .auto` → Verify: Unit test confirms manual `tracking_number` edit is preserved when a subsequent `.auto` sync runs.
- [ ] Task 3: **Gmail OAuth 2.0 (PKCE) + Keychain** — Implement `GmailAuthManager.swift` using `ASWebAuthenticationSession` (`gmail.readonly` scope) against a Google Cloud project set to **In Production** (avoids 7-day token expiry) and store refresh token in macOS Keychain → Verify: Sign-in completes once and `fetchAccessToken()` succeeds across app restarts.
- [ ] Task 4: **Gmail Backfill & Incremental `historyId` Sync** — Implement `GmailSyncService.swift`: initial 45-day search (`category:updates OR subject:(order OR shipped OR delivery OR tracking)`), save `historyId`, then poll `users.history.list` every 5 min → Verify: New test order email in Gmail appears in SQLite within 5s of manual `↻` sync.
- [ ] Task 5: **3-Stage Hybrid Email Extractor** — Build `OrderExtractor.swift`: (1) Parse `<script type="application/ld+json">` (`Schema.org/Order` & `ParcelDelivery`), (2) Run carrier AWB regexes (BlueDart, Shadowfax, Delhivery, DTDC, UPS, FedEx, DHL) + Order ID patterns, (3) Fallback to local Ollama (`llama3.2:3b`) or Gemini JSON-mode prompt for random indie shops → Verify: Test suite passes on sample Amazon.in, BlueDart, Shadowfax, and random Shopify/indie tee emails.
- [ ] Task 6: **Order Grouping & State Machine** — Match incoming emails to existing orders by `tracking_number`, `order_number`, or `gmail_thread_id` + merchant domain, advancing status (`Ordered → In Transit → Out for Delivery → Delivered`) without regressing → Verify: Sending a "Shipped" email updates the existing "Ordered" row instead of creating a duplicate.
- [ ] Task 7: **Live Courier Polling (Ship24 / TrackingMore)** — Add `CarrierTrackerService.swift` to poll Ship24 API for orders with non-Amazon AWBs (BlueDart, Shadowfax, Delhivery, UPS, etc.), plus 1-click deep-link URL builder for Amazon (`track.amazon.in`) and carriers → Verify: Passing a valid BlueDart/Shadowfax AWB populates live transit events; Amazon rows open the extracted Amazon tracking URL.
- [ ] Task 8: **Frosted Glass Popover UI & Inline Edit (`⌘K` + Tree View)** — Implement the Mizu-style Dark/Light glass popover (`MenuBarPopoverView.swift`), 3-tile Bento KPI strip, expandable tree sub-row with inline AWB/status editor + `Locked` badge, and `⌘K` filter bar → Verify: Visual layout matches Figma (`12:2` / `12:101`); editing an order inline locks the field and updates KPI counts immediately.
- [ ] Task 9: **WidgetKit Extension & Notifications** — Build `ParcelWidget.swift` (`systemSmall` + `systemMedium`) reading `OrderStore` from the shared App Group and trigger `UNUserNotificationCenter` when an order transitions to `Out for Delivery` → Verify: Desktop widget displays live orders and refreshes via `WidgetCenter.shared.reloadAllTimelines()` after sync.

## Done When
- [ ] App runs in the macOS menu bar (Dark & Light glass), automatically detects new orders and shipping updates from Gmail, polls BlueDart/Shadowfax/Delhivery via Ship24, handles Amazon via email milestones + deep link, updates Desktop Widgets, and preserves manual edits.

## Notes
- **Google Cloud OAuth Gotcha:** Set the OAuth consent screen publishing status to **In Production** (personal use—click "Advanced → Go to app" once) so refresh tokens do not expire every 7 days.
- **Amazon Logistics (`TBA...`):** Closed ecosystem with no public aggregator API; rely on Gmail milestone emails + Schema.org + extracted tracking deep link.
