import Foundation
import SwiftData
import SwiftUI
import UIKit
import UserNotifications

struct SettingsView: View {
    private static let syncTimingModes: [AlertProcessingMode] = [.instant, .dailyPrompt, .manual]

    @Environment(\.modelContext) private var modelContext
    @Environment(\.scenePhase) private var scenePhase
    @Environment(LiveEngineCoordinator.self) private var liveEngine: LiveEngineCoordinator?
    @AppStorage(AppPreferenceKey.completedOnboarding) private var completedOnboarding = true
    @AppAppearanceState private var appearance
    @AlertProcessingState private var processingState
    @PrimaryCurrencyState private var primaryCurrencyState
    @State private var selectedPrimaryCurrency = PrimaryCurrencySettings.currentCode
    @Query private var alerts: [InboxAlert]
    @Query(sort: \Account.name) private var accounts: [Account]
    @State private var notificationAuthStatus: UNAuthorizationStatus = .notDetermined
    @State private var showingEraseConfirmation = false
    @State private var resultMessage: String?

    private var waitingAlertCount: Int {
        StorageDiagnostic.from(statuses: alerts.map(\.status)).pending
    }

    private var isEraseBlocked: Bool {
        liveEngine?.isActive ?? false
    }

    private var shortcutCapabilities: ShortcutPlatformCapabilities {
        ShortcutPlatformCapabilities.current
    }

    private var shortcutConnectionSnapshot: ShortcutConnectionSnapshot {
        ShortcutConnectionSnapshot(alerts: alerts)
    }

    private var automationSetupSubtitle: String {
        if shortcutCapabilities.supportsShareableAutomations {
            let hasOneTap = ShortcutTemplate.ordered(for: shortcutCapabilities).contains {
                $0.canUseOneTapInstall(on: shortcutCapabilities)
            }
            if hasOneTap {
                return "1-tap setup for Apple Pay, App Notifications & Bank SMS"
            }
            return "Apple Pay, App Notifications & Bank SMS"
        }
        return "Apple Pay & Bank SMS (App Notifications require iOS 27+)"
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    generalSection
                    accountsSection
                    automationsAndSyncSection
                    privacyAndDataSection
                    advancedSection
                    versionFooter
                }
                .padding(.horizontal, 16)
                .padding(.top, 10)
                .padding(.bottom, 28)
            }
            .directionBCanvas()
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.large)
            .onAppear {
                selectedPrimaryCurrency = primaryCurrencyState.currentCode
            }
            .onChange(of: primaryCurrencyState.currentCode) { _, newValue in
                selectedPrimaryCurrency = newValue
            }
            .onChange(of: scenePhase) { _, newPhase in
                if newPhase == .active {
                    Task { await refreshNotificationAuthorizationStatus() }
                }
            }
            .task {
                await refreshNotificationAuthorizationStatus()
            }
            .confirmationDialog(
                "Erase every local record?",
                isPresented: $showingEraseConfirmation,
                titleVisibility: .visible
            ) {
                Button("Erase All Local Data", role: .destructive) { eraseAll() }
            } message: {
                Text("This cannot be undone. StillCent stores everything only on this iPhone.")
            }
            .alert(
                "StillCent",
                isPresented: Binding(
                    get: { resultMessage != nil },
                    set: { if !$0 { resultMessage = nil } }
                )
            ) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(resultMessage ?? "")
            }
        }
    }

    private var generalSection: some View {
        let isCurrencyConfirmedMatch = primaryCurrencyState.confirmedCode == selectedPrimaryCurrency

        return settingsSection("GENERAL") {
            VStack(spacing: 0) {
                if !primaryCurrencyState.isConfirmed {
                    HStack(spacing: 8) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.caption)
                            .foregroundStyle(DirectionBColor.amber)
                        Text("Alert processing is paused until you confirm a primary currency.")
                            .font(DirectionBFont.caption)
                            .foregroundStyle(DirectionBColor.amber)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(14)
                    .background(DirectionBColor.amberSoft)

                    DirectionBHairlineRule()
                }

                VStack(alignment: .leading, spacing: 10) {
                    HStack(alignment: .center, spacing: 12) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Primary currency")
                                .font(DirectionBFont.bodyMedium)
                                .foregroundStyle(DirectionBColor.inkPrimary)
                            Text("Default when an alert doesn't specify one")
                                .font(DirectionBFont.caption)
                                .foregroundStyle(DirectionBColor.inkMuted)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)

                        Picker("Primary currency", selection: $selectedPrimaryCurrency) {
                            ForEach(PrimaryCurrencySettings.supportedCodes, id: \.self) { code in
                                Text(code).tag(code)
                            }
                        }
                        .pickerStyle(.menu)
                        .tint(DirectionBColor.inkPrimary)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 2)
                        .directionBRecessed(cornerRadius: DirectionBRadius.chip)
                        .accessibilityIdentifier("settings-primary-currency-picker")
                    }

                    if !isCurrencyConfirmedMatch {
                        Button {
                            confirmSelectedPrimaryCurrency()
                        } label: {
                            Text("Confirm \(selectedPrimaryCurrency)")
                                .font(DirectionBFont.monoSmall)
                                .foregroundStyle(DirectionBColor.canvas)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 9)
                                .background(
                                    DirectionBColor.inkPrimary,
                                    in: RoundedRectangle(cornerRadius: DirectionBRadius.row, style: .continuous)
                                )
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("settings-confirm-primary-currency")
                    }
                }
                .animation(.easeInOut(duration: 0.18), value: isCurrencyConfirmedMatch)
                .padding(14)

                DirectionBHairlineRule()

                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Appearance")
                            .font(DirectionBFont.bodyMedium)
                            .foregroundStyle(DirectionBColor.inkPrimary)
                        Text("Paper Light / Carbon Dark")
                            .font(DirectionBFont.caption)
                            .foregroundStyle(DirectionBColor.inkMuted)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)

                    HStack(spacing: 2) {
                        ForEach(AppAppearanceMode.allCases) { mode in
                            let isSelected = appearance == mode
                            Button {
                                $appearance.wrappedValue = mode
                            } label: {
                                Text(mode.title)
                                    .font(DirectionBFont.monoBadge)
                                    .foregroundStyle(
                                        isSelected ? DirectionBColor.inkPrimary : DirectionBColor.inkMuted
                                    )
                                    .directionBSingleLineReadout()
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 5)
                                    .background {
                                        if isSelected {
                                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                                .fill(DirectionBColor.surface)
                                        }
                                    }
                            }
                            .buttonStyle(.plain)
                            .accessibilityAddTraits(isSelected ? .isSelected : [])
                            .accessibilityIdentifier("settings-appearance-\(mode.rawValue)")
                        }
                    }
                    .padding(2)
                    .directionBRecessed(cornerRadius: DirectionBRadius.chip)
                }
                .padding(14)
            }
        }
    }

    private var accountsSection: some View {
        settingsSection("ACCOUNTS") {
            NavigationLink {
                AccountsManagementView()
            } label: {
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Manage Accounts")
                            .font(DirectionBFont.bodyMedium)
                            .foregroundStyle(DirectionBColor.inkPrimary)
                        Text(
                            accounts.isEmpty
                                ? "Auto-created from Apple Pay, notifications & SMS"
                                : "Rename or merge \(accounts.count) local account\(accounts.count == 1 ? "" : "s")"
                        )
                        .font(DirectionBFont.caption)
                        .foregroundStyle(DirectionBColor.inkMuted)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)

                    Image(systemName: "chevron.right")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(DirectionBColor.inkMuted)
                }
                .padding(14)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("settings-manage-accounts-link")
        }
    }

    private var automationsAndSyncSection: some View {
        settingsSection("AUTOMATIONS & SYNC") {
            VStack(spacing: 0) {
                NavigationLink {
                    AutomationSetupView(capabilities: shortcutCapabilities)
                } label: {
                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Automation Setup")
                                .font(DirectionBFont.bodyMedium)
                                .foregroundStyle(DirectionBColor.inkPrimary)
                            Text(automationSetupSubtitle)
                                .font(DirectionBFont.caption)
                                .foregroundStyle(DirectionBColor.inkMuted)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)

                        Text(shortcutConnectionSnapshot.isAnyChannelConnected ? "CONNECTED" : "SETUP")
                            .font(DirectionBFont.monoBadge)
                            .foregroundStyle(
                                shortcutConnectionSnapshot.isAnyChannelConnected
                                    ? DirectionBColor.green
                                    : DirectionBColor.inkMuted
                            )
                            .padding(.horizontal, 7)
                            .padding(.vertical, 3)
                            .background(
                                shortcutConnectionSnapshot.isAnyChannelConnected
                                    ? DirectionBColor.greenSoft
                                    : DirectionBColor.surfaceRecessed,
                                in: RoundedRectangle(cornerRadius: DirectionBRadius.chip, style: .continuous)
                            )
                            .directionBSingleLineReadout()

                        Image(systemName: "chevron.right")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(DirectionBColor.inkMuted)
                    }
                    .padding(14)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("settings-automation-setup-link")

                DirectionBHairlineRule()

                VStack(alignment: .leading, spacing: 10) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Sync timing")
                            .font(DirectionBFont.bodyMedium)
                            .foregroundStyle(DirectionBColor.inkPrimary)
                        Text("Choose when incoming alerts are read on this iPhone")
                            .font(DirectionBFont.caption)
                            .foregroundStyle(DirectionBColor.inkMuted)
                    }

                    HStack(spacing: 2) {
                        ForEach(Self.syncTimingModes) { mode in
                            let isSelected = processingState.mode == mode
                            Button {
                                selectProcessingMode(mode)
                            } label: {
                                Text(mode.title)
                                    .font(DirectionBFont.monoBadge)
                                    .foregroundStyle(
                                        isSelected ? DirectionBColor.inkPrimary : DirectionBColor.inkMuted
                                    )
                                    .directionBSingleLineReadout()
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 7)
                                    .background {
                                        if isSelected {
                                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                                .fill(DirectionBColor.surface)
                                        }
                                    }
                            }
                            .buttonStyle(.plain)
                            .accessibilityAddTraits(isSelected ? .isSelected : [])
                            .accessibilityIdentifier("settings-processing-mode-\(mode.rawValue)")
                        }
                    }
                    .padding(2)
                    .directionBRecessed(cornerRadius: DirectionBRadius.chip)

                    Text(syncTimingSummary(for: processingState.mode))
                        .font(DirectionBFont.caption)
                        .foregroundStyle(DirectionBColor.inkMuted)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(14)

                if processingState.mode == .dailyPrompt {
                    DirectionBHairlineRule()

                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Daily reminder")
                                .font(DirectionBFont.bodyMedium)
                                .foregroundStyle(DirectionBColor.inkPrimary)
                            Text("Count-only reminder when alerts are waiting")
                                .font(DirectionBFont.caption)
                                .foregroundStyle(DirectionBColor.inkMuted)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)

                        DatePicker(
                            "Daily reminder",
                            selection: dailyPromptTimeBinding,
                            displayedComponents: .hourAndMinute
                        )
                        .labelsHidden()
                        .tint(DirectionBColor.vermilion)
                        .accessibilityIdentifier("settings-daily-prompt-time-picker")
                    }
                    .padding(14)
                }

                if Self.showsNotificationPermissionRow(for: processingState.mode) {
                    DirectionBHairlineRule()

                    notificationPermissionRow
                        .padding(14)
                }
            }
        }
    }

    private var privacyAndDataSection: some View {
        settingsSection("PRIVACY & DATA") {
            VStack(spacing: 0) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("100% On-Device Storage")
                        .font(DirectionBFont.bodyMedium)
                        .foregroundStyle(DirectionBColor.inkPrimary)

                    Text(
                        "Transactions and original alerts stay encrypted on this iPhone. "
                            + "Non-transaction messages are cleared automatically, with no cloud sync or analytics."
                    )
                    .font(DirectionBFont.caption)
                    .foregroundStyle(DirectionBColor.inkMuted)
                    .fixedSize(horizontal: false, vertical: true)
                }
                .padding(14)

                DirectionBHairlineRule()

                NavigationLink {
                    PrivacyDetailsView()
                } label: {
                    HStack(spacing: 12) {
                        Text("How your data is handled")
                            .font(DirectionBFont.bodyMedium)
                            .foregroundStyle(DirectionBColor.inkPrimary)
                        Spacer(minLength: 8)
                        Image(systemName: "chevron.right")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(DirectionBColor.inkMuted)
                    }
                    .padding(14)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("settings-privacy-details-link")

                DirectionBHairlineRule()

                Button {
                    completedOnboarding = false
                } label: {
                    HStack(spacing: 12) {
                        Text("Show Onboarding Again")
                            .font(DirectionBFont.bodyMedium)
                            .foregroundStyle(DirectionBColor.inkPrimary)
                        Spacer(minLength: 8)
                        Image(systemName: "chevron.right")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(DirectionBColor.inkMuted)
                    }
                    .padding(14)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("settings-show-onboarding-button")

                DirectionBHairlineRule()

                Button {
                    showingEraseConfirmation = true
                } label: {
                    Text("Erase All Local Data")
                        .font(DirectionBFont.caption.weight(.medium))
                        .foregroundStyle(DirectionBColor.vermilion)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 11)
                        .background(
                            DirectionBColor.vermilionSoft,
                            in: RoundedRectangle(cornerRadius: DirectionBRadius.row, style: .continuous)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: DirectionBRadius.row, style: .continuous)
                                .strokeBorder(DirectionBColor.vermilion, lineWidth: DirectionBRadius.hairline)
                        )
                }
                .buttonStyle(.plain)
                .disabled(isEraseBlocked)
                .opacity(isEraseBlocked ? 0.45 : 1.0)
                .padding(14)
                .accessibilityIdentifier("erase-all-data")
            }
        }
    }

    private var advancedSection: some View {
        settingsSection("ADVANCED") {
            NavigationLink {
                DiagnosticsView()
            } label: {
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Diagnostics & Processing")
                            .font(DirectionBFont.bodyMedium)
                            .foregroundStyle(DirectionBColor.inkPrimary)
                        Text("On-device AI status, inbox counters, retry & validation")
                            .font(DirectionBFont.caption)
                            .foregroundStyle(DirectionBColor.inkMuted)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)

                    Image(systemName: "chevron.right")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(DirectionBColor.inkMuted)
                }
                .padding(14)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("settings-diagnostics-toggle")
        }
    }

    private var versionFooter: some View {
        Text("StillCent · v\(appVersion)")
            .font(DirectionBFont.monoSmall)
            .foregroundStyle(DirectionBColor.inkMuted)
            .frame(maxWidth: .infinity, alignment: .center)
            .padding(.top, 4)
            .accessibilityIdentifier("settings-version-footer")
    }

    private func settingsSection<Content: View>(
        _ title: String,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(DirectionBFont.monoEyebrow)
                .foregroundStyle(DirectionBColor.inkMuted)
                .padding(.horizontal, 4)

            content()
                .frame(maxWidth: .infinity, alignment: .leading)
                .directionBCard(padding: 0, cornerRadius: DirectionBRadius.card)
        }
    }

    private var appVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0.2.0"
    }

    private func confirmSelectedPrimaryCurrency() {
        let waitingAlerts = waitingAlertCount
        PrimaryCurrencySettings.confirm(selectedPrimaryCurrency)
        Task {
            let pendingCount = AlertIngestionService.pendingAlertCount(in: modelContext)
            await DailySyncNotificationManager.refreshDailySchedule(pendingCount: pendingCount)
        }
        resultMessage =
            waitingAlerts > 0
            ? "Primary currency confirmed as \(selectedPrimaryCurrency). "
                + "Tap Sync Now on Home to process waiting alerts locally."
            : "Primary currency confirmed as \(selectedPrimaryCurrency) for future alerts."
    }

    private func syncTimingSummary(for mode: AlertProcessingMode) -> String {
        switch mode {
        case .instant:
            "Reads incoming alerts on this iPhone right away. Any alert paused while locked stays queued for Home."
        case .dailyPrompt:
            "Holds incoming alerts until your daily reminder time, then notifies you when alerts are waiting."
        case .manual:
            "Holds incoming alerts quietly on this iPhone until you tap Sync Now on Home."
        }
    }

    nonisolated static func retryStatusMessage(
        retried: Int,
        before: StorageDiagnostic,
        after: StorageDiagnostic
    ) -> String {
        DiagnosticsView.retryStatusMessage(retried: retried, before: before, after: after)
    }

    private var dailyPromptTimeBinding: Binding<Date> {
        Binding(
            get: { processingState.dailyTimeDate() },
            set: { newDate in
                let components = Calendar.current.dateComponents([.hour, .minute], from: newDate)
                let hour = components.hour ?? AlertProcessingSettings.defaultDailyHour
                let minute = components.minute ?? AlertProcessingSettings.defaultDailyMinute
                $processingState.setDailyTime(hour: hour, minute: minute)
                Task { await refreshDailySyncSchedule(requestPermissionIfNeeded: false) }
            }
        )
    }

    private var notificationPermissionRow: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Notifications")
                    .font(DirectionBFont.bodyMedium)
                    .foregroundStyle(DirectionBColor.inkPrimary)
                Text(notificationStatusDetail)
                    .font(DirectionBFont.caption)
                    .foregroundStyle(notificationStatusColor)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            switch notificationAuthStatus {
            case .authorized, .provisional, .ephemeral:
                Text("Allowed")
                    .font(DirectionBFont.monoSmall)
                    .foregroundStyle(DirectionBColor.green)
                    .directionBSingleLineReadout()
                    .accessibilityIdentifier("settings-notifications-allowed")
            case .denied:
                Button {
                    openSystemNotificationSettings()
                } label: {
                    Text("Open Settings")
                        .font(DirectionBFont.monoSmall)
                        .foregroundStyle(DirectionBColor.vermilion)
                }
                .buttonStyle(.plain)
                .directionBSingleLineReadout()
                .accessibilityIdentifier("settings-notifications-open-settings")
            case .notDetermined:
                Button {
                    Task { await requestNotificationPermissionAndRefresh() }
                } label: {
                    Text("Allow")
                        .font(DirectionBFont.monoBadge)
                        .foregroundStyle(DirectionBColor.vermilion)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(
                            DirectionBColor.vermilionSoft,
                            in: RoundedRectangle(cornerRadius: DirectionBRadius.chip, style: .continuous)
                        )
                }
                .buttonStyle(.plain)
                .directionBSingleLineReadout()
                .accessibilityIdentifier("settings-notifications-allow")
            @unknown default:
                EmptyView()
            }
        }
    }

    private var notificationStatusDetail: String {
        Self.notificationStatusDetail(for: notificationAuthStatus, mode: processingState.mode)
    }

    nonisolated static func showsNotificationPermissionRow(for mode: AlertProcessingMode) -> Bool {
        mode != .manual
    }

    nonisolated static func notificationStatusDetail(
        for status: UNAuthorizationStatus,
        mode: AlertProcessingMode
    ) -> String {
        switch (status, mode) {
        case (.authorized, .instant), (.provisional, .instant), (.ephemeral, .instant):
            "Count-only instant alerts are enabled. No amounts or alert text appear in notifications."
        case (.authorized, _), (.provisional, _), (.ephemeral, _):
            "Count-only reminders are enabled. No amounts or alert text appear in notifications."
        case (.denied, .instant):
            "Notifications are off in iOS Settings. Enable them to receive instant count-only sync alerts."
        case (.denied, _):
            "Notifications are off in iOS Settings. Enable them to receive the daily Sync Now prompt."
        case (.notDetermined, .instant):
            "Allow local notifications so StillCent can post count-only alerts after instant sync."
        case (.notDetermined, _):
            "Allow local notifications so StillCent can post your daily Sync Now reminder."
        @unknown default:
            "Local notification status unavailable."
        }
    }

    private var notificationStatusColor: Color {
        switch notificationAuthStatus {
        case .authorized, .provisional, .ephemeral:
            DirectionBColor.inkMuted
        case .denied:
            DirectionBColor.amber
        case .notDetermined:
            DirectionBColor.inkMuted
        @unknown default:
            DirectionBColor.inkMuted
        }
    }

    private func selectProcessingMode(_ mode: AlertProcessingMode) {
        $processingState.setMode(mode)
        Task { await refreshDailySyncSchedule(requestPermissionIfNeeded: mode != .manual) }
    }

    private func refreshNotificationAuthorizationStatus() async {
        notificationAuthStatus = await DailySyncNotificationManager.authorizationStatus()
    }

    private func requestNotificationPermissionAndRefresh() async {
        _ = await DailySyncNotificationManager.requestAuthorizationIfNeeded()
        await refreshNotificationAuthorizationStatus()
        let pendingCount = AlertIngestionService.pendingAlertCount(in: modelContext)
        await DailySyncNotificationManager.refreshDailySchedule(pendingCount: pendingCount)
    }

    private func refreshDailySyncSchedule(requestPermissionIfNeeded: Bool) async {
        if requestPermissionIfNeeded {
            _ = await DailySyncNotificationManager.requestAuthorizationIfNeeded()
            await refreshNotificationAuthorizationStatus()
        }
        let pendingCount = AlertIngestionService.pendingAlertCount(in: modelContext)
        await DailySyncNotificationManager.refreshDailySchedule(pendingCount: pendingCount)
    }

    private func openSystemNotificationSettings() {
        guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
        UIApplication.shared.open(url)
    }

    private func eraseAll() {
        do {
            AlertSyncCoordinator.shared.reset()
            AlertProcessingSettings.reset()
            DailySyncNotificationManager.clearAllSyncNotifications()
            liveEngine?.resetToIdle()
            try LocalDataService(context: modelContext).eraseAll()
            resultMessage = "All local StillCent data was erased."
        } catch {
            resultMessage = "The local data could not be completely erased. Please try again."
        }
    }
}

private struct PrivacyDetailsView: View {
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                sectionCard("LOCAL PROCESSING") {
                    VStack(alignment: .leading, spacing: 10) {
                        Label("Apple Intelligence runs on this iPhone", systemImage: "apple.intelligence")
                        Label("No network client or analytics", systemImage: "network.slash")
                        Label("No cloud sync or external servers", systemImage: "icloud.slash")
                    }
                    .font(DirectionBFont.bodyMedium)
                    .foregroundStyle(DirectionBColor.inkPrimary)
                    .padding(14)
                }

                sectionCard("AUTOMATIC SAVING & CONFIRMATION") {
                    Text(
                        "Payment alerts for accounts you have already confirmed are saved automatically "
                            + "on this iPhone. Alerts from unrecognized or ambiguous accounts, possible duplicates "
                            + "within 5 minutes, or incomplete messages wait for your quick confirmation."
                    )
                    .font(DirectionBFont.caption)
                    .foregroundStyle(DirectionBColor.inkMuted)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(14)
                }

                sectionCard("ORIGINAL ALERTS & CLEANUP") {
                    Text(
                        "Saved transactions keep their original alert text encrypted on this iPhone so you can "
                            + "verify details anytime. Alerts identified as non-transactions or dismissed by you "
                            + "automatically erase their message text, sender, and processing details, keeping only "
                            + "a minimal anonymous marker so the same message isn't imported again."
                    )
                    .font(DirectionBFont.caption)
                    .foregroundStyle(DirectionBColor.inkMuted)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(14)
                }

                sectionCard("DEVICE PROTECTION") {
                    Text(
                        "Your StillCent database is excluded from device backups and protected by iOS encryption "
                            + "after your first unlock following a restart, allowing Shortcuts to save alerts while "
                            + "your iPhone is locked."
                    )
                    .font(DirectionBFont.caption)
                    .foregroundStyle(DirectionBColor.inkMuted)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(14)
                }
            }
            .padding(16)
        }
        .directionBCanvas()
        .navigationTitle("Privacy")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func sectionCard<Content: View>(
        _ title: String,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(DirectionBFont.monoEyebrow)
                .foregroundStyle(DirectionBColor.inkMuted)
                .padding(.horizontal, 4)

            content()
                .frame(maxWidth: .infinity, alignment: .leading)
                .directionBCard(padding: 0, cornerRadius: DirectionBRadius.card)
        }
    }
}
