# Physical-Device Validation

Run this checklist on a signed, Apple Intelligence-capable iPhone before treating automatic Shortcuts ingestion or on-device extraction as release-ready. Never record, screenshot, or share real message bodies, senders, prompts, or extracted values outside the device.

## Prerequisites

- Physical Apple Intelligence-capable iPhone running iOS 26+ (and an iOS 27+ device when validating 1-tap iCloud Shortcut links and the `Notification` trigger).
- iPhone and Siri languages aligned to supported English (`en-US` model check); iPhone Region may remain India.
- Local signing configured in ignored `Config/Signing.local.xcconfig` (`DEVELOPMENT_TEAM` and `PRODUCT_BUNDLE_IDENTIFIER`). When authoring or testing iCloud Shortcut links on iOS 27+, keep `PRODUCT_BUNDLE_IDENTIFIER = com.manisharadwad.pocketfinancer` (from [Config/App.xcconfig](../Config/App.xcconfig)) so Shortcuts resolves the production AppIntent actions.

## iOS 26 vs. iOS 27+ Shortcuts onboarding & setup matrix

1. **iOS 26 (simulator or physical iPhone):**
   - Walk through **Onboarding** page 4 (`Connect with Shortcuts`) and **Settings → Automation Setup**.
   - Confirm **Apple Pay** and **Bank SMS** appear first with direct manual setup steps, and **App Notifications** displays the `REQUIRES iOS 27+` badge without dead-end instructions.
   - Verify **Copy Sample** in **Settings → Automation Setup** copies the synthetic test alert, and confirm skipping Shortcuts during onboarding reaches Home cleanly with `+` Manual Entry / Paste Alert working end-to-end (App Store Review Guideline 2.1 check).
   - Trigger an Apple Pay or Bank SMS automation and verify `ShortcutConnectionStatusBanner` flips from `Waiting for first shortcut alert…` to `Connected` with the matching channel pill checked.
2. **iOS 27+ physical iPhone (once iCloud Shortcut links are configured in `ShortcutTemplates.swift`):**
   - Tap **Add to Shortcuts ↗** on each of the 3 channel cards (**Apple Pay**, **App Notifications**, **Bank SMS**) and confirm iOS opens Apple's native **Add Shortcut** sheet with the trigger and Pocket Financer intent pre-wired (including `Notification Subtitle` on App Notifications).
   - Follow the post-import checklist on each imported shortcut: toggle the automation **ON**, choose cards/apps/SMS keyword, confirm **Run Immediately** and **Allow Running When Locked**, and tap **Always Allow** on first run.
   - Trigger a real or synthetic notification containing `Title`, `Subtitle`, and `Notification Body`; confirm it canonicalizes to `[<App>]\n<Title>\n<Subtitle>\n<Body>` (omitting duplicate/empty lines) and flips `ShortcutConnectionStatusBanner` to `Connected` with the **Notifications** pill checked.
   - Confirm skipping Shortcuts during onboarding reaches Home cleanly and `+` Manual Entry / Paste Alert works without any Shortcuts installed.

## Pipeline and Shortcuts matrix

1. **First run & currency:** Install and launch Pocket Financer once, complete onboarding, and confirm your primary currency.
2. **Initial Shortcuts proof:** Follow [shortcuts-setup.md](shortcuts-setup.md) to create a sender-free Message automation (`Message Contains → debited`, **Run Immediately**, passing `Shortcut Input → Content` to `Import Transaction Alert`).
3. **End-to-end transaction routing (synthetic alerts from another phone):**
   - **Unlinked account (first time):** Confirm the alert opens **Review** (`account_resolution_unresolved`), and confirming in **Review** atomically creates the `Transaction`, `Account`, and confirmed `SmsAccountAlias`.
   - **Linked account (outside 5 minutes):** Send a second valid `posted` alert for the same account more than 300 seconds later; confirm it auto-saves directly into **Transactions** without creating an `SmsReviewCase`.
   - **5-minute duplicate (`<= 300` seconds):** Send an identical-amount/direction alert for the same linked account within 300 seconds; confirm it routes to **Review** (`duplicate_possible`) instead of auto-saving.
4. **Tombstone privacy checks:**
   - Send a synthetic OTP or collect-request alert; confirm `SmsPrefilter` discards it as `tombstoned_excluded` with an empty body and no transaction.
   - Send a synthetic non-transaction balance/statement alert; confirm `FoundationSmsExtractor` `none` discards it as `tombstoned_none` with an empty body and redacted analysis/request JSON.
5. **Production-like triggers:** Replace the `debited` automation with separate sender-free automations for `Rs`, `INR`, and `₹`, and verify overlapping matches within 15 seconds coalesce cleanly.
6. **Locked-device & failure recovery:**
   - Lock the iPhone (after first unlock since reboot) and send a synthetic alert; confirm Shortcuts saves it without unlocking, and opening Pocket Financer processes the queued item.
   - Disable Apple Intelligence (or force-quit mid-drain), send a synthetic alert, re-enable Apple Intelligence, and open **What Happened** (`AlertProcessingDetailView`) to inspect `DecisionTraceTimeline`, stored attempt metadata, and retry behavior.

## Store-recovery and migration checks

1. Launch a Debug build with `--ui-testing-store-unavailable` and verify **Local store unavailable** blocks UI and Shortcut imports without deleting or replacing existing store files. Remove the launch argument and relaunch to confirm clean recovery.
2. Verify `SchemaMigrationTests` passes in Xcode / GitHub Actions CI so consecutive `PocketFinancerSchemaV1`..`V7` stores migrate forward without data loss.
