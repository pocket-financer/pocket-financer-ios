# Shortcuts Automation Setup (iOS 26+)

Pocket Financer cannot create, read, or modify personal Shortcuts automations. This one-time setup belongs to the iPhone owner. Pocket Financer supports **three independent intake channels** that merge automatically with zero double-counting:

1. **Apple Pay (`Transaction` trigger → `Import Wallet Transaction`)** — zero-AI instant background logging
2. **iOS 26 App Notifications (`Notification` trigger → `Import Transaction Alert`)** — global banking, wallet, UPI, and mail notifications
3. **Optional Bank SMS (`Message` trigger → `Import Transaction Alert`)** — optional for banks that still send SMS alerts

## Before starting

1. Install the latest Pocket Financer build and open it once so iOS indexes `Import Wallet Transaction` and `Import Transaction Alert`.
2. Complete onboarding and confirm your primary currency.
3. Never put a real bank SMS or account identifier in a screenshot, issue, or repository.

---

## Option 1: Apple Pay (`Transaction` trigger — Recommended)

Apple Shortcuts provides a dedicated **Transaction** trigger whenever you tap Apple Pay:

1. Open **Shortcuts** → **Automation** tab → **New Automation** (`+`).
2. Choose **Transaction** (Wallet).
3. Select the cards or passes you want to track (or **All Cards**).
4. Choose **Run Immediately**, then tap **Next** → **New Blank Automation**.
5. Tap **Add Action** → **Apps → Pocket Financer → Import Wallet Transaction**.
6. Map the parameters from **Shortcut Input**:
   - **Amount** → `Amount`
   - **Counterparty / Merchant** → `Merchant`
   - **Card or Pass** → `Card or Pass`
   - **Currency** (optional) → leave empty unless your pass omits the symbol
7. Tap **Done**.

`Import Wallet Transaction` parses amounts deterministically in the background without waiting for Apple Foundation Models, safely ignores Apple Wallet's `"0"`/empty quirk payloads, auto-creates/matches the Wallet pass account, and merges seamlessly if a companion bank notification or SMS arrives later.

---

## Option 2: iOS 26 App Notifications (`Notification` trigger)

Use this for Google Pay, PhonePe, Paytm, Monzo, Revolut, Wise, Chase, Amex, bank apps, and email alerts:

1. Open **Shortcuts** → **Automation** → **New Automation** (`+`).
2. Choose **Notification** (iOS 26+).
3. Select the financial or mail apps you want to monitor.
   - **Important:** Never select **Pocket Financer** itself (Pocket Financer also rejects self-notifications automatically as a loop guard).
4. Choose **Run Immediately**, then tap **Next** → **New Blank Automation**.
5. Add **Apps → Pocket Financer → Import Transaction Alert**.
6. Map the Shortcut variables:
   - **Message Body** → `Notification Body`
   - **Notification Title** → `Title`
   - **Source Application** → `App Name`
   - Leave **Sender** and **Received At** empty.
7. Tap **Done**.

Pocket Financer canonically formats notifications as `[<Source Application>]\n<Title>\n<Body>` so every word—including the app header—is selectable in the 4-Field Tap-Word Grounded Editor. Digit-less notifications (like Monzo or Google Pay) auto-save with the source app in the `Account` slot and automatically upgrade to the exact bank/card account if a companion bank alert pairs with them.

---

## Option 3: Optional Bank SMS (`Message` trigger)

If your banks send push notifications or you use Apple Pay exclusively, you can skip this step completely.

1. Open **Shortcuts** → **Automation** → **New Automation** (`+`).
2. Under **Communication**, choose **Message** (do not pick **Find Messages**).
3. Leave **Sender** empty and set **Message Contains** to a currency or verb token (create separate automations for `Rs`, `INR`, `₹`, or `$`, `EUR`, `debited` — Apple joins multiple criteria inside one trigger with **AND**).
4. Choose **Run Immediately**, then **New Blank Automation**.
5. Add **Apps → Pocket Financer → Import Transaction Alert**.
6. Set **Message Body** to **Shortcut Input → Content** once. Leave **Sender**, **Notification Title**, **Received At**, and **Source Application** empty.
7. Tap **Done**.

---

## Troubleshooting & Privacy

- **Locked device before first unlock (BFU):** Right after an iPhone reboot before the first passcode unlock, protected SwiftData storage is locked by iOS (`NSFileProtectionCompleteUntilFirstUserAuthentication`). Both intents fail closed with `localStoreUnavailable` rather than creating empty database files.
- **Lock-screen privacy:** Local progress notifications and Dynamic Island / Lock Screen Live Activities display only counts and sync stages—never amounts, counterparty names, or account digits.
- **Accounts Rename & Merge:** Visit **Settings → Accounts → Manage Accounts** to rename auto-created accounts or merge an Apple Pay pass (e.g., `Chase Sapphire`) with a bank card (`Chase ··1234`).

## References

- [WWDC26: Explore new automation features in Shortcuts](https://developer.apple.com/videos/play/wwdc2026/310/)
- [Apple: Communication triggers in Shortcuts](https://support.apple.com/en-lamr/guide/shortcuts/apdd711f9dff/ios)
- [Apple: Use variables in Shortcuts](https://support.apple.com/guide/shortcuts/use-variables-apdd02c2780c/ios)
- [Apple: Add parameters to an App Intent](https://developer.apple.com/documentation/appintents/adding-parameters-to-an-app-intent)
