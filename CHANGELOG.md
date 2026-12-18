# Changelog

All notable changes to StillCent for iOS will be recorded here by Release Please.

## [1.0.0](https://github.com/stillcent/stillcent-ios/compare/v0.2.0...v1.0.0) (2026-12-18)


### ⚠ BREAKING CHANGES

* rebrand to StillCent ([#38](https://github.com/stillcent/stillcent-ios/issues/38))

### Features

* add 3-mode alert processing, daily sync prompt, and Home Sync ([#26](https://github.com/stillcent/stillcent-ios/issues/26)) ([3a6a47b](https://github.com/stillcent/stillcent-ios/commit/3a6a47b9dca572d0bbe216749ea054ced22dc137))
* add Live Activity for foreground alert sync progress ([#29](https://github.com/stillcent/stillcent-ios/issues/29)) ([6dbdf54](https://github.com/stillcent/stillcent-ios/commit/6dbdf549227bfb9ec5b7aba84a76c0e679580001))
* **pipeline:** adopt alert-pipeline/2, Wallet Tap, and cross-source merging ([#32](https://github.com/stillcent/stillcent-ios/issues/32)) ([61c95ba](https://github.com/stillcent/stillcent-ios/commit/61c95baf29b1fc405af2fb75542644e2eed46559))
* rebrand to StillCent ([#38](https://github.com/stillcent/stillcent-ios/issues/38)) ([5409a9c](https://github.com/stillcent/stillcent-ios/commit/5409a9c06b557991c19bcf541df2148018d34bda))
* **shortcuts:** add 1-tap iOS 27+ onboarding, iOS 26 split, and live connection status ([#34](https://github.com/stillcent/stillcent-ios/issues/34)) ([3c1e65e](https://github.com/stillcent/stillcent-ios/commit/3c1e65e59661c84fda77a6cfc7c14960e8a78def))
* **ui:** Direction B (Rams Counterbalance) UX & UI redesign ([#21](https://github.com/stillcent/stillcent-ios/issues/21)) ([0f3cd28](https://github.com/stillcent/stillcent-ios/commit/0f3cd28a3c2c821b48741b8286636d7a1829b144))
* **ux:** consumer UX overhaul across onboarding, home, ledger, receipt, and settings ([#41](https://github.com/stillcent/stillcent-ios/issues/41)) ([729da45](https://github.com/stillcent/stillcent-ios/commit/729da45c358b91579526e5a0591be1dd6bf1ba8b))


### Bug Fixes

* resolve Xcode 26 SwiftUI and concurrency warnings ([#28](https://github.com/stillcent/stillcent-ios/issues/28)) ([5e4d783](https://github.com/stillcent/stillcent-ios/commit/5e4d783ddcefb2f6240503a6ac908da1da143139))
* **shortcuts:** expose optional AppIntent parameters and align iOS 27 Shortcuts copy ([#35](https://github.com/stillcent/stillcent-ios/issues/35)) ([6b8dac4](https://github.com/stillcent/stillcent-ios/commit/6b8dac419e95f58bd00f7abd7f39e028227abae7))
* **shortcuts:** update iCloud template links for StillCent ([#40](https://github.com/stillcent/stillcent-ios/issues/40)) ([da0a8dd](https://github.com/stillcent/stillcent-ios/commit/da0a8dd8f8c9031d36ed5a42f1de2e6454e9c7db))
* **sms:** sync native contract assets, Apple FM schema, and INT-04 prefilter ([#20](https://github.com/stillcent/stillcent-ios/issues/20)) ([f0523a1](https://github.com/stillcent/stillcent-ios/commit/f0523a1b52fca4b5b125de5ed6cdaa5fde3815c6))
* **sync:** harden iOS alert sync notifications, prefiltering, and settings UX ([#30](https://github.com/stillcent/stillcent-ios/issues/30)) ([6909593](https://github.com/stillcent/stillcent-ios/commit/690959391d902453734e36ebeb0781a836bfeea6))
* **transactions:** prevent pull-down header and filter strip overlap ([#24](https://github.com/stillcent/stillcent-ios/issues/24)) ([58a95c2](https://github.com/stillcent/stillcent-ios/commit/58a95c23abe92fc36cefa009246c5d8bc23b92b2))
* **transactions:** remove Paste Alert tab and align Manual Entry account menu ([#37](https://github.com/stillcent/stillcent-ios/issues/37)) ([7ba3e90](https://github.com/stillcent/stillcent-ios/commit/7ba3e90a1ad7b85c4be9578616151018a3d1d7dd))
* **ui:** preserve review word chip identifiers and harden UI test hittability ([#27](https://github.com/stillcent/stillcent-ios/issues/27)) ([661b056](https://github.com/stillcent/stillcent-ios/commit/661b05655fc7b99ca0b271b580935ebe6087d481))

## [0.2.0](https://github.com/stillcent/stillcent-ios/compare/v0.1.0...v0.2.0) (2026-12-01)


### Features

* add Android-parity SMS-grounded review UX and stabilize iOS pipeline ([#17](https://github.com/stillcent/stillcent-ios/issues/17)) ([bfa8f89](https://github.com/stillcent/stillcent-ios/commit/bfa8f899e9d61219d7e4c92ecd18c7b18c9f7fb1))
* add optional strict span coordinate check and remove synthetic model self-test ([#18](https://github.com/stillcent/stillcent-ios/issues/18)) ([fffdd90](https://github.com/stillcent/stillcent-ios/commit/fffdd905971d181a05edb0111a19e22f79d1197c))
* bootstrap private on-device iOS prototype ([#1](https://github.com/stillcent/stillcent-ios/issues/1)) ([4bf1b55](https://github.com/stillcent/stillcent-ios/commit/4bf1b55f306440d670e441b6fe8d01bab3559b49))
* consolidate SMS processing pipeline ([#15](https://github.com/stillcent/stillcent-ios/issues/15)) ([96db187](https://github.com/stillcent/stillcent-ios/commit/96db1870d8877bd391c71734bbbd0f7222511ffd))
* expose transaction pipeline audit trail ([#2](https://github.com/stillcent/stillcent-ios/issues/2)) ([0d846f3](https://github.com/stillcent/stillcent-ios/commit/0d846f35f4e8135dc1e794ff91fe09056381079d))
* **transactions:** add account-based filtering menu and pill ([#19](https://github.com/stillcent/stillcent-ios/issues/19)) ([a6d0aed](https://github.com/stillcent/stillcent-ios/commit/a6d0aed4e2ff3124ab919fac78319f392a1d09a7))


### Bug Fixes

* prevent inactive launch processing freeze ([968c3dc](https://github.com/stillcent/stillcent-ios/commit/968c3dce3a78613216b7b15b0419ef777a88cf0d))

## 0.1.0

- Bootstrap the native, local-first iOS application and transaction ingestion vertical slice.
