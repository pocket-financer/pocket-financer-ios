# Shortcuts Automation Setup (iOS 26 & iOS 27+)

Pocket Financer cannot create, read, or modify personal Shortcuts automations. This one-time setup belongs to the iPhone owner. Pocket Financer supports **three independent intake channels** that merge automatically with zero double-counting:

1. **Apple Pay (`Wallet` trigger on iOS 27+ / `Transaction` trigger on iOS 26 → `Import Wallet Transaction`)** — zero-AI instant background logging (**iOS 26 & iOS 27+**)
2. **App Notifications (`Notification` trigger → `Import Transaction Alert`)** — global banking, wallet, UPI, and mail notifications (**iOS 27+ only**)
3. **Optional Bank SMS (`Message` trigger → `Import Transaction Alert`)** — optional for banks that still send SMS alerts (**iOS 26 & iOS 27+**)

| Capability | iOS 26 | iOS 27+ |
| --- | --- | --- |
| **Apple Pay** | Manual setup (`Transaction` trigger, `Run Immediately`) | 1-tap iCloud Shortcut link + inline manual fallback (`Wallet` trigger) |
| **App Notifications** | Not available on iOS 26 | 1-tap iCloud Shortcut link + inline manual fallback (`Notification` trigger) |
| **Bank SMS** | Manual setup (`Message` trigger, `Run Immediately`) | 1-tap iCloud Shortcut link + inline manual fallback (`Message` trigger) |

> **Why iOS 26 and iOS 27+ differ:** In **iOS 27** (WWDC26 Session 310), Apple introduced the native **Notification** automation trigger, moved automation triggers inline at the top of regular shortcuts under the **`Automation`** action category (replacing the old `Run Immediately` toggle with **`Automation`** ON and **`Notify`** OFF), and added shareable iCloud Shortcut links for automations. On **iOS 26**, Apple Pay and Bank SMS work right away via the **Automation** tab manual steps below, while App Notifications unlock automatically once you update to iOS 27+.

## Before starting

1. Install the latest Pocket Financer build and open it once so iOS indexes `Import Wallet Transaction` and `Import Transaction Alert` (including all optional parameters under `(⌄)` such as `Notification Subtitle`).
2. Complete onboarding and confirm your primary currency.
3. Never put a real bank SMS or account identifier in a screenshot, issue, or repository.

---

## Quick Install (iOS 27+ Only)

On **iOS 27+**, you can install pre-wired automation templates in one tap directly from **Onboarding** or **Settings → Automation Setup** once the template iCloud Shortcut links are configured in [ShortcutTemplates.swift](../PocketFinancer/Shared/ShortcutTemplates.swift):

1. Tap **Add to Shortcuts ↗** on any channel card (**Apple Pay**, **App Notifications**, or **Bank SMS**) to open Apple's native **Add Shortcut** sheet with the inline trigger and Pocket Financer action pre-wired.
2. Tap **Add Shortcut**.
3. **Unlock the imported automation** (Apple always delivers shared automations with the trigger toggled **OFF** for security):
   - Open the imported shortcut in **Shortcuts** and toggle **`Automation` ON**.
   - Pick your cards/passes (Apple Pay), financial/mail apps (App Notifications), or SMS keyword (Bank SMS), and keep **`Notify` OFF** for silent background execution.
   - Confirm **`Show When Run` is OFF** inside the Pocket Financer action's **`(⌄)`** disclosure, and allow running when locked / tap **Always Allow** if prompted on first run.

### Live Connection Verification

Both **Onboarding** and **Settings → Automation Setup** display a live connection status banner (`ShortcutConnectionStatusBanner`). As soon as Pocket Financer receives its first alert from any Shortcuts automation—including a synthetic test alert—the banner flips automatically from **Waiting for first shortcut alert…** to **Connected** and marks the active channel pill.

> **On iOS 26 (or offline):** Use the direct manual setup steps below for **Option 1 (Apple Pay)** and **Option 3 (Bank SMS)**. OS-aware manual setup steps also remain available inside an expandable section on every iOS 27+ template card.

---

## Option 1: Apple Pay (`Import Wallet Transaction` — iOS 26 & iOS 27+, Recommended)

### On iOS 27+ (inline `Wallet` trigger)

1. Open **Shortcuts** and tap **`+`** to create a new shortcut (dismiss/bypass the *"Describe a Shortcut"* prompt if shown).
2. In the action picker, open **`Automation`** → **`Apps`** → **`Wallet`** (*"When I tap a Wallet Card or Pass"*).
3. Select the cards or passes you want to track (or **All Cards**), keep **`Automation` ON**, and toggle **`Notify` OFF** for silent background execution.
4. Add **Apps → Pocket Financer → Import Wallet Transaction**.
5. Expand the blue **`(⌄)`** chevron on the Pocket Financer action to reveal all optional parameters and map from **Shortcut Input**:
   - **Amount** → `Amount`
   - **Counterparty / Merchant** → `Merchant`
   - **Card or Pass** → `Card or Pass`
   - **Currency** (optional) → leave empty unless your pass omits the symbol
6. Toggle **`Show When Run` OFF** and tap **Done**.

### On iOS 26 (`Automation` tab → `Transaction` trigger)

1. Open **Shortcuts** → **Automation** tab → **New Automation** (`+`).
2. Choose **Transaction** (Wallet).
3. Select the cards or passes you want to track (or **All Cards**).
4. Choose **Run Immediately**, then tap **Next** → **New Blank Automation**.
5. Tap **Add Action** → **Apps → Pocket Financer → Import Wallet Transaction**.
6. Expand **`(⌄)`** to map parameters from **Shortcut Input** (**Amount** → `Amount`, **Counterparty / Merchant** → `Merchant`, **Card or Pass** → `Card or Pass`, **Currency** optional) and toggle **`Show When Run` OFF**.
7. Tap **Done**.

`Import Wallet Transaction` parses amounts deterministically in the background without waiting for Apple Foundation Models, safely ignores Apple Wallet's `"0"`/empty quirk payloads, auto-creates/matches the Wallet pass account, and merges seamlessly if a companion bank notification or SMS arrives later.

---

## Option 2: App Notifications (`Notification` trigger — iOS 27+ Only)

Use this on **iOS 27+** for Google Pay, PhonePe, Paytm, Monzo, Revolut, Wise, Chase, Amex, bank apps, and email alerts. (On iOS 26, Apple's Shortcuts app does not provide a Notification trigger.)

1. Open **Shortcuts** and tap **`+`** to create a new shortcut (dismiss/bypass the *"Describe a Shortcut"* prompt if shown).
2. In the action picker, open **`Automation`** → **`Apps`** → **`Notification`** (*"When I receive a notification from ..."*).
3. Select the financial or mail apps you want to monitor.
   - **Important:** Never select **Pocket Financer** itself (Pocket Financer also rejects self-notifications automatically as a loop guard).
4. Keep **`Automation` ON** and toggle **`Notify` OFF** for silent background execution.
5. Add **Apps → Pocket Financer → Import Transaction Alert**.
6. Expand the blue **`(⌄)`** chevron on the Pocket Financer action to reveal all optional parameters and map all 4 Shortcut variables from **Shortcut Input**:
   - **Message Body** → `Notification Body`
   - **Notification Title** → `Title`
   - **Notification Subtitle** → `Subtitle`
   - **Source Application** → `App Name`
   - Leave **Sender** and **Received At** empty.
7. Toggle **`Show When Run` OFF** and tap **Done**.

Pocket Financer canonically formats notifications as:

```text
[<Source Application>]
<Title>
<Subtitle>
<Body>
```

Empty lines and duplicate `Subtitle` lines (matching `Title` or `Body`) are omitted automatically so every word—including the app header and subtitle—is selectable in the 4-Field Tap-Word Grounded Editor. Digit-less notifications (like Monzo or Google Pay) auto-save with the source app in the `Account` slot and automatically upgrade to the exact bank/card account if a companion bank alert pairs with them.

---

## Option 3: Optional Bank SMS (`Message` trigger — iOS 26 & iOS 27+)

If your banks send push notifications (on iOS 27+) or you use Apple Pay exclusively, you can skip this step completely.

### On iOS 27+ (inline `Message` trigger)

1. Open **Shortcuts** and tap **`+`** to create a new shortcut (dismiss/bypass the *"Describe a Shortcut"* prompt if shown).
2. In the action picker, open **`Automation`** → **`Communication`** → **`Message`** (do not pick **Find Messages**).
3. Leave **Sender** empty and set **Message Contains** to a currency or verb token (create separate shortcuts for `Rs`, `INR`, `₹`, or `$`, `EUR`, `debited` — Apple joins multiple criteria inside one trigger with **AND**).
4. Keep **`Automation` ON** and toggle **`Notify` OFF** for silent background execution.
5. Add **Apps → Pocket Financer → Import Transaction Alert**.
6. Set **Message Body** to **Shortcut Input → Content**. Expand the blue **`(⌄)`** chevron to confirm **Notification Title**, **Notification Subtitle**, **Sender**, **Received At**, and **Source Application** are empty, and toggle **`Show When Run` OFF**.
7. Tap **Done**.

### On iOS 26 (`Automation` tab → `Message` trigger)

1. Open **Shortcuts** → **Automation** tab → **New Automation** (`+`).
2. Under **Communication**, choose **Message** (do not pick **Find Messages**).
3. Leave **Sender** empty and set **Message Contains** to a currency or verb token (create separate automations for `Rs`, `INR`, `₹`, or `$`, `EUR`, `debited` — Apple joins multiple criteria inside one trigger with **AND**).
4. Choose **Run Immediately**, then tap **Next** → **New Blank Automation**.
5. Add **Apps → Pocket Financer → Import Transaction Alert**.
6. Set **Message Body** to **Shortcut Input → Content**, expand **`(⌄)`** to leave **Sender**, **Notification Title**, **Notification Subtitle**, **Received At**, and **Source Application** empty, and toggle **`Show When Run` OFF**.
7. Tap **Done**.

---

## Maintainer Authoring & Link Update Guide

Shortcuts binds third-party AppIntent actions to the app's bundle identifier. Before authoring or updating the 3 iCloud Shortcut links on an **iOS 27+ iPhone**:

1. **Verify the production bundle ID:** Local `Config/Signing.local.xcconfig` overrides `PRODUCT_BUNDLE_IDENTIFIER` (for example with a `.dev` suffix for local Xcode testing). Production iCloud links **must** be exported from a build using **`com.manisharadwad.pocketfinancer`** (defined in [Config/App.xcconfig](../Config/App.xcconfig)); otherwise published links will not resolve the App Store or TestFlight build.
2. **Clean install & re-index parameters:** After changing any AppIntent `parameterSummary`, clean the Xcode build folder (**Product → Clean Build Folder**), reinstall Pocket Financer on your iOS 27+ iPhone, and open the app once so Shortcuts re-indexes every parameter exposed under `(⌄)`.
3. **Create the 3 template shortcuts in Apple Shortcuts (iOS 27+):** For each template, tap **`+`** to create a new shortcut (dismiss *"Describe a Shortcut"* if shown), add the inline trigger from the **`Automation`** category, keep **`Automation` ON** and **`Notify` OFF**, expand **`(⌄)`** on the Pocket Financer action to map fields and toggle **`Show When Run` OFF**, then tap the **Share** button in the bottom toolbar → **Copy iCloud Link**:
   - **Template 1 — `Pocket Financer · Apple Pay`:** **`Automation` → `Apps` → `Wallet`** (*"When I tap a Wallet Card or Pass"*) → **Apps → Pocket Financer → Import Wallet Transaction** → map `Amount` → `Shortcut Input → Amount`, `Counterparty / Merchant` → `Shortcut Input → Merchant`, `Card or Pass` → `Shortcut Input → Card or Pass`, leave `Currency` empty, toggle **`Show When Run` OFF**.
   - **Template 2 — `Pocket Financer · App Notifications`:** **`Automation` → `Apps` → `Notification`** (leave app filter generic/empty so recipients pick their own financial apps) → **Apps → Pocket Financer → Import Transaction Alert** → map `Message Body` → `Shortcut Input → Notification Body`, `Notification Title` → `Shortcut Input → Title`, `Notification Subtitle` → `Shortcut Input → Subtitle`, `Source Application` → `Shortcut Input → App Name`, leave `Sender` and `Received At` empty, toggle **`Show When Run` OFF**.
   - **Template 3 — `Pocket Financer · Bank SMS`:** **`Automation` → `Communication` → `Message`** (leave Sender empty; set `Message Contains` to a default keyword such as `debited` or an Import Question) → **Apps → Pocket Financer → Import Transaction Alert** → map `Message Body` → `Shortcut Input → Content`, leave `Notification Title`, `Notification Subtitle`, `Sender`, `Received At`, and `Source Application` empty, toggle **`Show When Run` OFF**.
4. Paste the `https://www.icloud.com/shortcuts/<id>` URLs into `ShortcutTemplateLinks` in [PocketFinancer/Shared/ShortcutTemplates.swift](../PocketFinancer/Shared/ShortcutTemplates.swift):
   - `applePayURLString`
   - `appNotificationsURLString`
   - `bankSMSINRURLString`, `bankSMSRsURLString`, `bankSMSRupeeURLString`
5. Run `scripts/format.sh --lint && scripts/test.sh` to verify URL validation and tests pass.

---

## Troubleshooting & Privacy

- **Locked device before first unlock (BFU):** Right after an iPhone reboot before the first passcode unlock, protected SwiftData storage is locked by iOS (`NSFileProtectionCompleteUntilFirstUserAuthentication`). Both intents fail closed with `localStoreUnavailable` rather than creating empty database files.
- **Lock-screen privacy:** Local progress notifications and Dynamic Island / Lock Screen Live Activities display only counts and sync stages—never amounts, counterparty names, or account digits.
- **Accounts Rename & Merge:** Visit **Settings → Accounts → Manage Accounts** to rename auto-created accounts or merge an Apple Pay pass (e.g., `Chase Sapphire`) with a bank card (`Chase ··1234`).

## References

- [WWDC26 Session 310: Explore new automation features in Shortcuts (iOS 27)](https://developer.apple.com/videos/play/wwdc2026/310/)
- [Apple: Communication triggers in Shortcuts](https://support.apple.com/en-lamr/guide/shortcuts/apdd711f9dff/ios)
- [Apple: Use variables in Shortcuts](https://support.apple.com/guide/shortcuts/use-variables-apdd02c2780c/ios)
- [Apple: Add parameters to an App Intent](https://developer.apple.com/documentation/appintents/adding-parameters-to-an-app-intent)
