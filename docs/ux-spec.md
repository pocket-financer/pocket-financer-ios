# StillCent — Rams Counterbalance UX & UI Design Specification

> **Canonical Cross-Platform Blueprint** for `stillcent-android` (Jetpack Compose) and `stillcent-ios` (SwiftUI).  
> **Interactive Behavioral Reference:** `docs/design/direction-b-ux-prototype.html` (open in browser or inspect directly — every screen, interaction, state transition, and visual proportion in the HTML prototype is the approved behavioral target).  
> **Brand Mark SVG:** `docs/design/brand-b-rams-counterbalance.svg`

---

## 1. Design Philosophy & First Principles

- **Rams Counterbalance — Swiss Precision Editorial:** Inspired by Dieter Rams / Braun industrial instruments (*"Less, but better"*).
- **Materiality:** Flat warm gallery paper (Light) and machined carbon (Dark), crisp `1px` structural hairlines, disciplined `12–16dp/pt` corner radii, generous breathing room, zero decorative gradients, zero drop shadows, zero fake glassmorphism bloat.
- **Color as Signal Only:** Neutral paper/carbon carries 90% of the interface. Color carries exact semantic meaning:
  - **Signal Vermilion** = Outflow intensity, Needs Review / attention, Amount grounded highlight, destructive actions.
  - **Ledger Green** = Inflow intensity, positive net, Account grounded highlight, healthy / verified states.
  - **Warm Amber** = Direction grounded highlight (`debited` / `credited` / `Sent` / `Spent`).
- **Consumer-First Language & Option A Progressive Disclosure:** Primary surfaces stay calm, everyday, and free of internal engineering jargon (`grounded`, `tombstones`, `retention state`, `synthetic test alert`, `CloudKit`, `per-token telemetry`). Deep technical and audit transparency remains 100% accessible one tap away via quiet secondary disclosures (`Technical details`, `Processing & Audit Details`, and `Settings → Advanced → Diagnostics & Processing`).
- **Counterparty Everywhere:** Always use `"Counterparty"` (never `"Merchant"`) so peer-to-peer transfers and friend payments are first-class alongside stores.
- **True Cross-Platform Parity with Honest OS Forks:** Same 3 tabs, same tokens, same Cash-Flow Heatmap, same Vertical Timeline, same 4-field Tap-Word Editor for Confirm & Edit, same Settings principles. Differences exist *only* where OS capabilities genuinely differ (Android SMS permissions + `llama.cpp` live token stream vs. iOS Shortcuts automation + Apple Intelligence stage transitions).
- **Theme Default:** **Follow System** (`Auto`), with an explicit in-app `Auto / Light / Dark` override in Settings.

---

## 2. Shared Design Tokens (Exact Values)

### 2.1 Color Palette

| Token | Paper Light (`Auto` Day / `Light`) | Carbon Dark (`Auto` Night / `Dark`) | Usage |
| :--- | :---: | :---: | :--- |
| `canvas` | `#F4F1EA` | `#121315` | Screen background & timeline time-badge mask |
| `surface` | `#FAF8F4` | `#1B1C1F` | Cards, bottom navigation bar, modal sheets |
| `surfaceRecessed` | `#EAE5DA` | `#24262B` | Empty heatmap cells, segmented control wells, timeline date header bands |
| `inkPrimary` | `#121315` | `#F4F1EA` | Primary text, active filter pills, Counterparty highlight |
| `inkMuted` | `#68635B` | `#9A958B` | Secondary text, captions, inactive icons/labels |
| `rule` | `#DDD7CB` | `#2B2D32` | `1px` card borders and internal list dividers |
| `ruleStrong` | `#C5BEB0` | `#3E4148` | Vertical timeline spine, month dividers, switch outlines |
| `vermilion` | `#DF4926` | `#E85B3A` | Outflow peak, review dot/badge, Amount highlight, destructive button |
| `vermilionSoft` | `rgba(223,73,38,0.12)` | `rgba(232,91,58,0.18)` | Tinted pill/banner backgrounds (Needs Review header, jump highlight, erase fill) |
| `green` | `#1A7A4C` | `#2CA56A` | Inflow peak, positive net, Account highlight, healthy permission/model status |
| `greenSoft` | `rgba(26,122,76,0.12)` | `rgba(44,165,106,0.18)` | Verified / positive pill tint |
| `amber` | `#B4691E` | `#E09B4B` | Direction grounded token highlight |
| `amberSoft` | `rgba(180,105,30,0.14)` | `rgba(224,155,75,0.20)` | Direction badge tint |

### 2.2 Heatmap 4-Step Intensity Scales

| Level | Outflow (Light) | Outflow (Dark) | Inflow (Light) | Inflow (Dark) |
| :---: | :---: | :---: | :---: | :---: |
| `0` (empty) | `#EAE5DA` | `#24262B` | `#EAE5DA` | `#24262B` |
| `1` | `#F2D2C7` | `#3E241E` | `#CFE4D7` | `#1B3327` |
| `2` | `#EBAA95` | `#6B3224` | `#9AC8AD` | `#205239` |
| `3` | `#E47A5A` | `#A8442C` | `#57A37B` | `#257A50` |
| `4` (peak) | `#DF4926` | `#E85B3A` | `#1A7A4C` | `#2CA56A` |

### 2.3 Typography & Layout Rules
- **UI Text:** Native sans (`SF Pro` on iOS, clean system sans on Android).
- **Numeric / Technical Text:** Monospace with **tabular digits** (`fontFeatureSettings = "tnum"` in Compose; `.monospacedDigit()` / `.monospaced()` in SwiftUI) for all amounts, timestamps, dates, account suffixes (`··4821`), source evidence, and live decoded tokens.
- **No Wrapping on Compact Arrow Readouts:** Directional arrows (`↑`, `↓`) and figures (`₹1.5L`, `₹71.9k`) must always stay on a single line (`maxLines = 1` / `.fixedSize()`).
- **Corner Radii:** Cards & sheets `16dp/pt`; inner rows/buttons/inputs `12dp/pt`; chips/pills full capsule or `8dp/pt`; heatmap cells `3dp/pt`.

---

## 3. Information Architecture (3 Tabs — Full Parity)

Retire Android's standalone `Insights` tab (`Screen.Insights` / `InsightsScreen`). Both Android and iOS standardize on **3 tabs**:

| Tab | Android / iOS Role | Active Indicator |
| :--- | :--- | :--- |
| **Home** | Cash-Flow Heatmap instrument, contextual readout, max 1 operational strip above heatmap (when active/pending), Needs Confirmation strip (when `> 0`), Day-1 Get Started card (when empty), Recent / Selected-Day activity | Icon + label in `inkPrimary` + `4dp` Vermilion dot underneath |
| **Transactions** | Vertical Chronological Timeline, Search + Direction/Account filters, single deduplicated live processing row, pinned Needs Confirmation queue, Amount-First `+ Add` sheet | Same + Vermilion count badge when `reviewCount > 0` |
| **Settings** | 5 clean consumer sections (`General`, `Accounts`, `Automations & Sync`, `Privacy & Data`, `Advanced`), with dedicated `Diagnostics & Processing` sub-screen (Option A) | Same |

---

## 4. Detailed Feature & Interaction Specifications

### 4.1 Home Screen & Cash-Flow Heatmap

1. **Header Bar:**
   - Left: Rams Counterbalance brand mark (`24dp/pt`) + `StillCent` + subtle mono eyebrow `ON-DEVICE · <PRIMARY_CURRENCY>`.
   - Right:
     - **Android:** Compact `Sync` button (triggers 7-day recent SMS scan, or opens Live Engine Inspector if already running).
     - **iOS:** Compact `+ Add` button (opens Amount-First Add Transaction sheet). The toolbar `Sync` button appears only when alerts are waiting or actively syncing, staying hidden when idle.
2. **Operational Strips Above Heatmap (Max 1, Strict Priority):**
   - Priority order on iOS: `PrimaryCurrencyConfirmationBanner` (only if primary currency is unconfirmed) → Active Sync strip (`"Reading alerts on this iPhone"` · `X of Y` · `View ›`) → Pending Sync strip (`"N new alerts ready"` · `"Tap to update your ledger"` · `Sync Now`) → transient sync notice strip.
   - On Android, Initial Model Setup or broken SMS permission recovery still surfaces cleanly when blocking action is required.
   - When healthy & idle, **zero operational banners appear** above the Heatmap.
3. **Hero + Cash-Flow Heatmap Instrument Card:**
   - **Top Header Row:**
     - Left: Context label — defaults to current month (e.g. `DEC 2026 · THIS MONTH`). When a day tile is selected, changes to `<DAY_HEADING>` (e.g. `SAT 29 NOV`) + inline `Reset` button.
     - Right: 3-way segmented control **`Out` | `In` | `Net`** (**default: `Out`**).
     - Multi-currency rule: StillCent never blends currencies without FX rates. If the user has transactions in `> 1` currency, display a compact currency selector pill (`INR ▾`) alongside the mode switch defaulting to primary currency.
   - **Hero Readout (Full Width Below Top Row):**
     - Large tabular mono headline amount matching the active mode (`Out` = outflow total, `In` = inflow total in green, `Net` = signed net).
     - Single-line breakdown beneath: mode label (`Outflow` / `Inflow` / `Net cash flow`) + inline `↑ <inflow>` (green, non-wrapping) + inline `↓ <outflow>` (vermilion, non-wrapping).
   - **Horizontally Scrollable Heatmap Grid:**
     - **7 rows** (Mon–Sun) with pinned left weekday rail (`M`, `W`, `F`, `S`).
     - **Scroll anchor:** Defaults scrolled all the way to the **right edge (Today)**, scrolling left into prior months. Today's tile has a crisp `1.5dp` inset border in `inkPrimary`.
     - **Clean Month-Column Breaks:** Each month begins on its own column aligned to its true weekday row (empty slots before the 1st of the month stay blank), separated from the preceding month by a straight `1px` vertical hairline (`ruleStrong`) with a breathing gutter and a clickable uppercase mono month header (`SEP ↗`, `OCT ↗`, `NOV ↗`, `DEC ↗`; include year on January crossings e.g. `JAN '26 ↗`).
     - **Intensity Scaling (Percentile Bucketing):** Never use linear max-scaling. Compute thresholds from non-zero daily values in the active currency across the loaded range at **P28 / P58 / P84** → levels `1..4`.
       - `Out` mode: `out1..out4` on daily debits.
       - `In` mode: `in1..in4` on daily credits.
       - `Net` mode: diverging `in1..in4` for `net > 0`, `out1..out4` for `net < 0`, `surfaceRecessed` for no activity, and `surfaceRecessed` with a subtle center ring/dot for non-zero balanced days (`in == out`).
     - **Empty / Day-1 State:** Render a clean trailing 12-week grid of recessed empty cells with Today framed so the instrument looks purposeful even with 0 transactions. Below the heatmap (when `verifiedTransactions.isEmpty && selectedDay == nil`), show an actionable **Get Started** card offering **Connect Automatic Capture** (if no shortcut alerts received yet) and **Add Your First Entry**, which hides automatically once `>= 1` transaction exists.
   - **Tap-a-Month → Monthly Statement Sheet:**
     - Tapping any month label opens a modal bottom sheet displaying:
       1. 3-up Cash Flow cards (`Outflow`, `Inflow`, `Net`).
       2. `Top Outflow Counterparties` (ranked horizontal progress bars using real counterparty names — no speculative AI categories). Tapping a row dismisses the sheet and jumps to `Transactions` pre-filtered to that counterparty.
       3. `By Account` split (transaction count, outflow, inflow per account). Tapping a row dismisses the sheet and jumps to `Transactions` pre-filtered to that account.
   - **Tap-a-Day → Coupled Activity Feed + Contextual Timeline Jump:**
     - Tapping any day tile locks a `inkPrimary` selection ring onto that tile (tapping again clears selection), updates the Hero Readout to that day, and filters the Activity Feed below to that day's transactions.
     - Selected day header uses `<DAY_HEADING>` directly (no `"ENTRIES · "` prefix).
     - **Activity Feed Header Action (`Timeline ›`):**
       - **No day selected:** Enabled `Timeline ›` → switches to `Transactions` at the top (latest).
       - **Selected day has ≥ 1 entry:** Enabled `Timeline (<d MMM>) ›` → switches to `Transactions`, clears conflicting search/direction/account filters so the day is guaranteed visible, scrolls directly to that date's section header, and highlights that header band with a `vermilionSoft` tint + `3dp` Vermilion left bar.
       - **Selected day has 0 entries:** Disabled & muted (`~35%` opacity, non-clickable) right next to `"No transactions on this day"`.
4. **Compact Needs Confirmation Strip (Below Heatmap):**
   - Rendered **only when `openReviewCount > 0`**. Single card with Vermilion dot, `"<N> transaction(s) to confirm"`, `"Quick check before they're finalized"`, and `"Review ›"` action opening the confirmation queue.

---

### 4.2 Transactions Screen — Vertical Chronological Timeline

1. **Ordering (Locked):** **Monotonic Newest-First** — days ordered newest-first (`TODAY` → `YESTERDAY` → older) AND entries within each day ordered newest-first (`18:42` → `08:51`). Scrolling downward always moves continuously backward in time; freshly captured transactions appear at the very top of `TODAY`.
2. **Sticky Top Chrome (Unified Parity):**
   - Header: `Transactions` + eyebrow `CHRONOLOGICAL TIMELINE`, plus Search icon button and platform action (`Sync` on Android, `+ Add` on iOS). Expanding Search replaces the header inline with a crisp search bar (`Counterparty, amount, account…`).
   - Horizontal filter strip: Direction pills (`All`, `Out`, `In`) `|` Account pills (`All Accounts`, each owned account e.g. `HDFC ··4821`, plus `Unassigned` if any exist). Active pills use inverted `inkPrimary` fill + `canvas` text.
   - Empty state copy (iOS): `"Transactions appear here automatically once Shortcuts are connected, or tap + Add."`
3. **Amount-First Quick Add (`Add Transaction` on iOS):**
   - Centered hero card at top: `Outflow (−)` | `Inflow (+)` pill toggle + large tabular monospace amount input (auto-focused on appear) + currency pill menu.
   - Detail card below: optional `Counterparty`, single-line `Account` menu, and editable compact `DatePicker` (`Date & Time`, defaulting to `.now`).
   - Crisp footer note: `"Saved directly to your local ledger — great for cash or split expenses."`
4. **Pinned Active Sections Above Timeline (Only when non-empty):**
   - **Single Deduplicated Live Processing Row** (see §4.4).
   - **Pinned `NEEDS CONFIRMATION (N)` Card** with `vermilionSoft` header band and `"Tap to confirm"` hint; tapping any item opens the Unified 4-Field Tap-Word Editor in Confirm mode.
5. **Day-Bounded Vertical Timeline:**
   - **Date Header Band:** Full-width bar on `surfaceRecessed` bordered top & bottom by `rule`: left shows uppercase mono date (`TODAY · THU 04 DEC`, `YESTERDAY · WED 03 DEC`, `SAT 29 NOV`), right shows daily inflow (`+₹...` in green) and outflow (`−₹...` in muted/ink).
   - **Vertical Spine:** A `1px` line (`ruleStrong`) runs vertically through the left rail (`~42dp/pt` from leading edge), **starting cleanly beneath the Date Header and terminating at the day's last transaction** — breaking cleanly across date boundaries (never running through date headers).
   - **Overlapping Time Nodes:** Centered over the vertical rail for each entry is a `canvas`-filled pill bordered by `rule` containing a `6px` semantic dot (`vermilion` for debit, `green` for credit) + tabular mono `HH:MM`.
   - **Entry Row (Right of Rail):** Compact `surface` card bordered by `rule`: Counterparty name + account label (`HDFC ··4821`) on left; signed tabular mono amount on right (`green` for credit, `inkPrimary` for debit).
6. **Receipt & Processing Details (Tap any Transaction):**
   - Header: **`Receipt`** + **`Edit`** button (enabled on **BOTH Android and iOS**) + Close button.
   - Body:
     - Hero card (Direction eyebrow `OUTFLOW · DEBIT` / `INFLOW · CREDIT`, large tabular mono amount, Counterparty).
     - Metadata card (`Account`, `Date & Time`, `Captured via` with human-friendly channel/source name e.g. `Apple Pay · On-device`, `Bank SMS · On-device`, `Manual entry`).
     - **Original Alert Card** (retained locally for saved transactions on both platforms):
       - **Android:** Header `ORIGINAL SMS` (or `SOURCE SMS · LOCAL EVIDENCE`), inner top bar `from <sender>`, monospace full raw SMS body.
       - **iOS:** Header **`ORIGINAL ALERT`** / **`ORIGINAL ALERTS (N)`**, monospace full forwarded alert body (`InboxAlert.rawBody`), showing `from <sender>` *only* if `sender` is non-empty.
     - **Quiet Audit Disclosure Card (iOS):** Muted secondary card **`Processing & Audit Details ›`** at the bottom navigating to **`Processing Details`**.
     - **`Delete Transaction`** button (destructive vermilion, with confirmation dialog).
   - **Processing Details Screen (`AlertProcessingDetailView` on iOS):**
     - Top plain-English outcome summary card (status badge, plain-English outcome headline & sentence, linked amount/counterparty/account when saved, contextual review/retry actions).
     - Single structured **`AUDIT INSPECTOR`** card of 4 collapsed `DisclosureGroup`s:
       1. `Decision Trace` (Direction B styled `DecisionTraceTimeline`, contract & gate metadata).
       2. `Extractor Request & Response` (model API, guided/greedy metadata, request/response JSON, nested collapsed `Pinned instructions`).
       3. `Source Metadata` (channel, source app, sender, retention state, raw alert body or privacy-cleared note).
       4. `Database Record Values` (Transaction and Account row fields).
     - No `"What Apple does not expose"` filler block.

---

### 4.3 Unified 4-Field Tap-Word Editor (Confirm & Edit — Both Platforms)

One reusable UI component powers **both** confirming queued alerts (`Confirm Transaction`) **and** editing saved transactions (`Edit Transaction`) across **both Android and iOS**:

1. **Header & Context Banner:**
   - **Confirm mode:** Title **`Confirm Transaction`**, eyebrow **`QUICK CHECK`**, plain-English reason banner (plus duplicate-merge banner when applicable).
   - **Edit mode:** Title **`Edit Transaction`**, eyebrow **`EDIT TRANSACTION`**, calm instruction banner.
   - Subtle muted secondary link **`Processing details ›`** (never vermilion primary accent).
2. **Step 1 (`1 · SELECT A DETAIL TO FIX`) — 2×2 Field Selector Switches:**
   - **`Counterparty`** (`inkPrimary` highlight, **multi-word** toggleable)
   - **`Amount`** (`vermilion` highlight, **multi-word** toggleable — e.g. `INR` + `1,450.00` or single numeric token)
   - **`Direction`** (`amber` highlight, word-grounded — tapping words like `debited` / `Spent` / `Sent` / `credited` / `received` auto-infers Debit/Credit — **plus** an explicit `Debit | Credit` segmented switch shown whenever `Direction` is active so ambiguous or wording-free alerts are always solvable!)
   - **`Account`** (`green` highlight, **multi-word** toggleable — e.g. `HDFC` + `Bank` + `A/c` + `*4821` + owned account matching/creation)
3. **Step 2 (`2 · TAP WORDS IN THE ALERT`) — Tap-Word Source Box:**
   - Active field indicator (`Editing: <field>`) + tappable monospace word chips inside a `surface` frame (`ruleStrong` border). Tapping a word assigns it to the currently selected field and highlights it in that field's semantic color (automatically unassigning it from any previous field).
4. **Optional Manual Fallback (Collapsed Disclosure):**
   - Expandable `"Type custom value or pick saved account"` section beneath the token box (auto-expanded when no source alert text is present) for edge cases where a counterparty code is cryptic (e.g. `RAZORPAY*BLRTK` → `Blue Tokai`), or the user wants to switch/create an account. Keeps word-tapping as the effortless 95% default.
5. **Footer Actions:**
   - **Confirm mode:** `Not a Transaction` (discards & clears sensitive text locally) + **`Confirm & Save`**.
   - **Edit mode:** `Cancel` + **`Save Changes`** (or **`Confirm & Save`** for transactions awaiting confirmation; commits projection edit & preserves audit revision history).

---

### 4.4 Live Processing Transparency Architecture (Fixing Home/Transactions Redundancy)

Replaces the previous Android redundancy where `TransactionsScreen` could render *both* a generic unsettled Room `"Processing"` card and `SmsPipelineActivityCard` for the exact same SMS, while `HomeScreen` duplicated full telemetry cards and sheets.

1. **Single Root Sheet (`LiveEngineInspectorSheet` / `"Syncing Alerts"` on iOS):**
   - Lifted to the app root (`StillCentRoot` on Android; `AppRootView` on iOS).
   - **Android:** Displays Source SMS, 4-stage pipeline (`1 · Deterministic Prefilter` → `2 · Local Prompt & Context` → `3 · Grounded Selection` → `4 · Encrypted Persistence` with `DONE / LIVE / WAIT` statuses), **Live Decoded Tokens** streaming terminal box (`tok/s` + real-time token delta from `llama.cpp`), and `Stop Active Sync`.
   - **iOS (`Syncing Alerts`):** Displays a top progress summary (`"Reading alert X of Y"` + progress bar + plain-English current step), the live source alert text and 4-stage pipeline expanded by default (`Prefilter`, `Local Extraction`, `Verification`, `Encrypted Save`), and **`Stop Sync`** (no `"per-token telemetry is not exposed"` filler card).
2. **Zero Duplicate Cards:**
   - **Home:** At most **one compact strip** above the heatmap (`pulsing vermilion dot` · `Reading alerts on this iPhone` · `X of Y` · `View ›` on iOS; `Local engine active` · `1/3 · Decoding` · `Inspect →` on Android). Disappears completely when idle.
   - **Transactions:** **One single deduplicated live row** above `Needs Confirmation` (`Processing · <sender>` · `Live Tokens →` on Android / `Opens Syncing Alerts` on iOS). Any in-flight operation currently represented by live telemetry **must suppress** its corresponding unsettled `sms_processing_operations` DB row so two cards never represent the same SMS.
   - Tapping `View ›` / `Inspect` / `Live Tokens →` from *either* tab opens the exact same root sheet.

---

### 4.5 Settings Screen, Onboarding & Dedicated Diagnostics (Option A)

Plain `Settings` title (no buzzword subtitles). On iOS, Settings is organized into **5 clean consumer sections** plus a quiet footer (`StillCent · vX.Y`), with technical AI diagnostics and inbox counters housed in a dedicated **Advanced → Diagnostics & Processing** screen (`DiagnosticsView`):

1. **General (Shared):**
   - Primary currency picker: streamlined steady-state when already confirmed (no permanent disabled `"Confirmed <CODE>"` button), while preserving the `PrimaryCurrencySettings.confirmedCode` safety boundary via an inline `Confirm <CODE>` button whenever unconfirmed or changed.
   - `Appearance` 3-way segmented control: `Auto` (Follow System) · `Light` · `Dark`.
2. **Accounts (iOS):**
   - `Manage Accounts` link.
3. **Automations & Sync (iOS) / SMS & Permissions (Android):**
   - *Android:* `Automatic SMS processing` switch + 3 real permission health rows (`Read messages`, `Receive new alerts`, `Background progress notifications`) showing `Allowed` (green) vs `Needs attention` (vermilion) with inline recovery buttons (`Restore SMS access` / `Allow notifications` / `App settings`) only when needed.
   - *iOS:* `Automation Setup` navigation link (with live `CONNECTED` / `SETUP` badge and OS-aware subtitle), `Sync timing` (`Instant | Daily | Manual`), `Daily reminder` time picker (when `Daily`), and count-only `Notifications` status row.
     - **Automation Setup (`AutomationSetupView`) — OS-Aware Flow:**
       - **Live Connection Banner (`ShortcutConnectionStatusBanner`):** Shown inside **Settings → Automation Setup** (removed from Onboarding to avoid an alarming amber `PENDING` banner on Day 1), reactively reading `InboxAlert` (`origin == .shortcut`) to flip from `Waiting for first alert…` (`READY`) to `Connected · N of M active` (`LIVE`) with per-channel pills (`Apple Pay`, `Notifications` on iOS 27+, `Bank SMS`).
       - **iOS 27+:** Shows 1-tap **Add to Shortcuts ↗** cards (when iCloud Shortcut template links are configured) with a 3-step `AFTER ADDING` unlock checklist (toggle **`Automation` ON**, select cards/apps/keyword and keep **`Notify` OFF**, keep **`Show When Run` OFF** on the StillCent action) plus a collapsible manual setup disclosure.
       - **iOS 26:** Orders available channels first (**Apple Pay**, **Bank SMS**) with direct **Automation** tab manual steps (`Transaction` / `Message`, `Run Immediately`, `Show When Run` OFF), and renders an honest `REQUIRES iOS 27+` (`amber` on `amberSoft`) badge on **App Notifications**.
       - Single clean **Apple Shortcuts** (`Open ↗`) launcher inside `Automation Setup` (no stacked duplicate `ShortcutsLink` on top-level Settings, and no contributor `"SYNTHETIC TEST ALERT"` card).
   - **Onboarding (4 Pages on iOS):**
     1. `Your finances stay yours` — explains automatic on-device alert capture with 3 consumer points (`Automatic from your alerts`, `No bank login or account linking`, `Completely on-device`).
     2. `Smart, completely on-device` — plain-English Apple Intelligence explanation + `ModelStatusView` (`Apple Intelligence Ready` upfront, locale/language probes tucked under collapsed `Technical details` disclosure).
     3. `Choose your primary currency` — wheel picker displaying symbol + code + full currency name (e.g. `₹ INR — Indian Rupee`).
     4. `Turn on automatic capture` — clean scannable channel rows (`Apple Pay`, `Bank & UPI Notifications`, `Bank SMS`) with 1-tap `Add ↗` / `Set Up ↗` / `iOS 27+`, plus `Start Tracking` and `Skip for now`.
4. **Privacy & Data:**
   - Plain-English `100% On-Device Storage` summary (transactions and original alerts stay encrypted on this iPhone; non-transaction messages are cleared automatically; no cloud sync or analytics).
   - *(iOS)* `How your data is handled` (`PrivacyDetailsView` in plain English) & `Show Onboarding Again`.
   - Destructive **`Erase All Local Data`** button (`vermilion` text & border on `vermilionSoft` fill), safely disabled while sync work runs.
5. **Advanced → Diagnostics & Processing (Option A):**
   - *Android:* Collapsed accordion housing `Use GBNF grammar`, `Strict span coordinate check`, `Device Hardware`, and `Llama Engine` status.
   - *iOS:* Single navigation row **`Diagnostics & Processing ›`** pushing `DiagnosticsView`:
     - **On-Device AI:** `ModelStatusView` (with collapsed `Technical details`) + `Strict span coordinate check` switch.
     - **Local Inbox Counters:** `Waiting`, `Needs confirmation`, `Imported`, `Cleared non-transactions`, `Duplicates merged`.
     - **Recovery:** `Retry Saved Alerts` action.
6. **Footer:** Quiet centered version label (`StillCent · vX.Y`).

---

## 5. Phased Implementation Plan (Android + iOS)

Execute phase by phase, verifying builds and tests after every phase:

- **Phase 1 — Rams Counterbalance Theme & Tokens Foundation**
  - Android: Update `ui/theme/{Color,Theme,Type,AppTypography}.kt`, add `Auto / Light / Dark` appearance preference store, add Rams Counterbalance vector logo composable.
  - iOS: Add `Shared/Theme/` Rams Counterbalance token system (`Color`, `Typography`, `Surface` modifiers) + `Auto / Light / Dark` `@AppStorage` preference + Rams Counterbalance SwiftUI `Shape`/vector mark.
- **Phase 2 — 3-Tab Shell & Root Deduplicated Live Engine Inspector**
  - Android: Remove `Screen.Insights` from bottom tabs (`StillCentRoot.kt`, `Screen.kt`), lift unified `LiveEngineInspectorSheet` to `StillCentRoot`, deduplicate `processingOperations` against live telemetry in `TransactionsViewModel`/`TransactionsScreen`, and replace Home's stacked banners with the single compact active strip.
  - iOS: Style `MainTabView` to the 3-tab bar with review badge, lift unified processing inspector sheet to `AppRootView`, and align Home's compact active strip + Transactions' single live row.
- **Phase 3 — Home & Cash-Flow Heatmap + Monthly Statement Sheet**
  - Android & iOS: Build the shared-math Cash-Flow Heatmap (`Out | In | Net` defaulting to `Out`, P28/P58/P84 percentile bucketing, clean month-column breaks with vertical hairlines, tap-a-day coupling, tap-a-month Monthly Statement Sheet, and Jump-to-Day navigation into Transactions with disabled button state on empty days).
- **Phase 4 — Vertical Timeline Ledger & Unified 4-Field Tap-Word Editor**
  - Android & iOS: Build the Monotonic Newest-First day-bounded Vertical Timeline with overlapping `HH:MM` nodes + unified Search/Direction/Account filter bar + Receipt (separate Original Alert card).
  - Android & iOS: Reskin 4-field tap-word Confirm/Edit (`Counterparty`, `Amount`, `Direction` + fallback switch, `Account`) to Rams Counterbalance and wire **Edit Transaction** on both platforms to reuse the exact same Tap-Word Editor (plus collapsible manual fallback).
- **Phase 5 — Settings Redesign, Onboarding Alignment & Consumer UX Overhaul**
  - Android & iOS: Restyle `SettingsScreen.kt` and `SettingsView.swift` into clean Rams Counterbalance consumer groups (iOS 5-section IA + dedicated `DiagnosticsView`), consumer-first copy across Onboarding, Home, Transactions, Receipt, Processing Details, and Automation Setup.
  - Run full Android unit + Compose UI tests (`./gradlew testDebugUnitTest` + visual verification on emulator) and iOS test suite (`./scripts/test.sh` where macOS/Xcode is available, plus strict Swift compilation/parity audit).
