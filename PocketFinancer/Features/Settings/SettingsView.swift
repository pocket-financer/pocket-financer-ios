import AppIntents
import Foundation
import SwiftData
import SwiftUI
import UIKit
import UserNotifications

struct SettingsView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.scenePhase) private var scenePhase
    @Environment(LiveEngineCoordinator.self) private var liveEngine: LiveEngineCoordinator?
    @AppStorage(AppPreferenceKey.completedOnboarding) private var completedOnboarding = true
    @AppStorage(ExtractionValidationSettings.strictSpanCoordinatesKey)
    private var strictSpanCoordinates = ExtractionValidationSettings.defaultStrictSpanCoordinates
    @AppAppearanceState private var appearance
    @AlertProcessingState private var processingState
    @PrimaryCurrencyState private var primaryCurrencyState
    @State private var selectedPrimaryCurrency = PrimaryCurrencySettings.currentCode
    @Query private var alerts: [InboxAlert]
    @Query(sort: \Account.name) private var accounts: [Account]
    @State private var modelDiagnostic: ModelDiagnostic?
    @State private var notificationAuthStatus: UNAuthorizationStatus = .notDetermined
    @State private var diagnosticsExpanded = false
    @State private var retrying = false
    @State private var showingEraseConfirmation = false
    @State private var resultMessage: String?

    private var diagnostics: StorageDiagnostic {
        StorageDiagnostic.from(statuses: alerts.map(\.status))
    }

    private var retryEligibleCount: Int {
        diagnostics.pending + diagnostics.needsReview
    }

    private var isEraseBlocked: Bool {
        retrying || (liveEngine?.isActive ?? false)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    currencyAndAppearanceSection
                    accountsSection
                    shortcutsIngestionSection
                    onDeviceAISection
                    dataAndPrivacySection
                    advancedDiagnosticsSection
                    aboutSection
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
                guard modelDiagnostic == nil else { return }
                let loaded = await ModelDiagnostics.loadCurrent()
                guard !Task.isCancelled else { return }
                modelDiagnostic = loaded
            }
            .confirmationDialog(
                "Erase every local record?",
                isPresented: $showingEraseConfirmation,
                titleVisibility: .visible
            ) {
                Button("Erase All Local Data", role: .destructive) { eraseAll() }
            } message: {
                Text("This cannot be undone. Pocket Financer does not keep a cloud backup.")
            }
            .alert(
                "Pocket Financer",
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

    private var currencyAndAppearanceSection: some View {
        let isCurrencyConfirmedMatch = primaryCurrencyState.confirmedCode == selectedPrimaryCurrency

        return settingsSection("CURRENCY & APPEARANCE") {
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
                    HStack(alignment: .top, spacing: 12) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text("Primary currency")
                                .font(DirectionBFont.bodyMedium)
                                .foregroundStyle(DirectionBColor.inkPrimary)
                            Text(
                                "Used only when a message has no explicit currency. "
                                    + "Each processing attempt keeps its original snapshot."
                            )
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
                        .padding(.horizontal, 8)
                        .padding(.vertical, 2)
                        .directionBRecessed(cornerRadius: DirectionBRadius.chip)
                    }

                    Button {
                        let waitingAlerts = diagnostics.pending
                        PrimaryCurrencySettings.confirm(selectedPrimaryCurrency)
                        Task {
                            let pendingCount = AlertIngestionService.pendingAlertCount(in: modelContext)
                            await DailySyncNotificationManager.refreshDailySchedule(pendingCount: pendingCount)
                        }
                        resultMessage =
                            waitingAlerts > 0
                            ? "Primary currency confirmed as \(selectedPrimaryCurrency). "
                                + "Tap Sync on Home to process waiting alerts locally."
                            : "Primary currency confirmed as \(selectedPrimaryCurrency) for future alert processing."
                    } label: {
                        Text(
                            isCurrencyConfirmedMatch
                                ? "Confirmed \(selectedPrimaryCurrency)"
                                : "Confirm \(selectedPrimaryCurrency)"
                        )
                        .font(DirectionBFont.monoSmall)
                        .foregroundStyle(
                            isCurrencyConfirmedMatch ? DirectionBColor.inkMuted : DirectionBColor.canvas
                        )
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 9)
                        .background(
                            isCurrencyConfirmedMatch ? DirectionBColor.surfaceRecessed : DirectionBColor.inkPrimary,
                            in: RoundedRectangle(cornerRadius: DirectionBRadius.row, style: .continuous)
                        )
                        .overlay {
                            if isCurrencyConfirmedMatch {
                                RoundedRectangle(cornerRadius: DirectionBRadius.row, style: .continuous)
                                    .strokeBorder(DirectionBColor.rule, lineWidth: DirectionBRadius.hairline)
                            }
                        }
                    }
                    .buttonStyle(.plain)
                    .disabled(isCurrencyConfirmedMatch)
                    .opacity(isCurrencyConfirmedMatch ? 0.65 : 1.0)
                    .accessibilityIdentifier("settings-confirm-primary-currency")
                }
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

    private var shortcutsIngestionSection: some View {
        settingsSection("ALERT PROCESSING & SHORTCUTS") {
            VStack(spacing: 0) {
                VStack(alignment: .leading, spacing: 10) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Alert processing")
                            .font(DirectionBFont.bodyMedium)
                            .foregroundStyle(DirectionBColor.inkPrimary)
                        Text("Choose when forwarded Shortcut alerts run locally")
                            .font(DirectionBFont.caption)
                            .foregroundStyle(DirectionBColor.inkMuted)
                    }

                    HStack(spacing: 2) {
                        ForEach(AlertProcessingMode.allCases) { mode in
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

                    Text(processingState.mode.summaryDescription)
                        .font(DirectionBFont.caption)
                        .foregroundStyle(DirectionBColor.inkMuted)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(14)

                if processingState.mode == .dailyPrompt {
                    DirectionBHairlineRule()

                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Daily prompt time")
                                .font(DirectionBFont.bodyMedium)
                                .foregroundStyle(DirectionBColor.inkPrimary)
                            Text("Fires only when waiting alerts exist")
                                .font(DirectionBFont.caption)
                                .foregroundStyle(DirectionBColor.inkMuted)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)

                        DatePicker(
                            "Daily prompt time",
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

                DirectionBHairlineRule()

                NavigationLink {
                    AutomationSetupView()
                } label: {
                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Automation Setup")
                                .font(DirectionBFont.bodyMedium)
                                .foregroundStyle(DirectionBColor.inkPrimary)
                            Text("Apple Pay, iOS 26 App Notifications & optional Bank SMS")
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

                DirectionBHairlineRule()

                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Open Shortcuts App")
                                .font(DirectionBFont.bodyMedium)
                                .foregroundStyle(DirectionBColor.inkPrimary)
                            Text("Automations are personal OS settings")
                                .font(DirectionBFont.caption)
                                .foregroundStyle(DirectionBColor.inkMuted)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)

                        if let shortcutsURL = URL(string: "shortcuts://") {
                            Link("Launch ↗", destination: shortcutsURL)
                                .font(DirectionBFont.monoSmall)
                                .foregroundStyle(DirectionBColor.vermilion)
                        }
                    }

                    ShortcutsLink()
                        .shortcutsLinkStyle(.automaticOutline)
                }
                .padding(14)

                DirectionBHairlineRule()

                Button {
                    Task { await retrySavedAlerts() }
                } label: {
                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Retry Saved Alerts")
                                .font(DirectionBFont.bodyMedium)
                                .foregroundStyle(DirectionBColor.inkPrimary)
                            Text(
                                retryEligibleCount > 0
                                    ? "Re-run extractor on \(retryEligibleCount) saved "
                                        + "alert\(retryEligibleCount == 1 ? "" : "s")"
                                    : "No waiting or review alerts to retry"
                            )
                            .font(DirectionBFont.caption)
                            .foregroundStyle(DirectionBColor.inkMuted)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)

                        Text(retrying ? "Retrying…" : "Retry")
                            .font(DirectionBFont.monoSmall)
                            .foregroundStyle(DirectionBColor.vermilion)
                    }
                    .padding(14)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(retrying || retryEligibleCount == 0)
                .opacity((retrying || retryEligibleCount == 0) ? 0.5 : 1.0)
                .accessibilityIdentifier("retry-saved-alerts")
            }
        }
    }

    private var onDeviceAISection: some View {
        let statusLabel: String
        let statusColor: Color
        if let modelDiagnostic {
            statusLabel = modelDiagnostic.isReady ? "Available" : "Unavailable"
            statusColor = modelDiagnostic.isReady ? DirectionBColor.green : DirectionBColor.amber
        } else {
            statusLabel = "Checking…"
            statusColor = DirectionBColor.inkMuted
        }

        return settingsSection("ON-DEVICE AI") {
            VStack(spacing: 0) {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 8) {
                        Text("Apple Foundation Models")
                            .font(DirectionBFont.cardTitle)
                            .foregroundStyle(DirectionBColor.inkPrimary)
                        Spacer(minLength: 8)
                        Text(statusLabel)
                            .font(DirectionBFont.monoSmall)
                            .foregroundStyle(statusColor)
                            .directionBSingleLineReadout()
                    }

                    Text(
                        modelDiagnostic?.detail
                            ?? "System on-device language model. No cloud inference or external API calls."
                    )
                    .font(DirectionBFont.caption)
                    .foregroundStyle(DirectionBColor.inkMuted)
                    .fixedSize(horizontal: false, vertical: true)
                }
                .padding(14)

                DirectionBHairlineRule()

                HStack(alignment: .top, spacing: 12) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Strict span coordinate check")
                            .font(DirectionBFont.bodyMedium)
                            .foregroundStyle(DirectionBColor.inkPrimary)
                        Text(
                            "When off, extracted evidence text is verified verbatim without requiring "
                                + "exact model offsets."
                        )
                        .font(DirectionBFont.caption)
                        .foregroundStyle(DirectionBColor.inkMuted)
                        .fixedSize(horizontal: false, vertical: true)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)

                    Toggle("Strict span coordinate check", isOn: $strictSpanCoordinates)
                        .labelsHidden()
                        .tint(DirectionBColor.vermilion)
                        .accessibilityIdentifier("settings-strict-span-coordinates")
                }
                .padding(14)
            }
        }
    }

    private var dataAndPrivacySection: some View {
        settingsSection("DATA & PRIVACY") {
            VStack(spacing: 0) {
                VStack(alignment: .leading, spacing: 8) {
                    Text(
                        "Saved transactions keep the original forwarded alert body locally inside the "
                            + "encrypted store as audit evidence."
                    )
                    .font(DirectionBFont.body)
                    .foregroundStyle(DirectionBColor.inkPrimary)
                    .fixedSize(horizontal: false, vertical: true)

                    Text(
                        "Alerts rejected as non-transactions are erased into body-free tombstones. No cloud sync."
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

                DirectionBHairlineRule()

                Button {
                    showingEraseConfirmation = true
                } label: {
                    Text("Erase all local financial data")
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

    private var advancedDiagnosticsSection: some View {
        settingsSection("ADVANCED DIAGNOSTICS") {
            VStack(spacing: 0) {
                Button {
                    withAnimation(.easeInOut(duration: 0.18)) {
                        diagnosticsExpanded.toggle()
                    }
                } label: {
                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(diagnosticsExpanded ? "Hide technical details" : "Show technical details")
                                .font(DirectionBFont.bodyMedium)
                                .foregroundStyle(DirectionBColor.inkPrimary)
                            Text("Local inbox counts & diagnostic counters")
                                .font(DirectionBFont.caption)
                                .foregroundStyle(DirectionBColor.inkMuted)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)

                        Text(diagnosticsExpanded ? "−" : "+")
                            .font(DirectionBFont.monoAmount)
                            .foregroundStyle(DirectionBColor.vermilion)
                    }
                    .padding(14)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("settings-diagnostics-toggle")

                if diagnosticsExpanded {
                    DirectionBHairlineRule()

                    VStack(alignment: .leading, spacing: 10) {
                        Text("Local Inbox Diagnostics")
                            .font(DirectionBFont.monoEyebrow)
                            .foregroundStyle(DirectionBColor.inkMuted)

                        DiagnosticRow(title: "Waiting", value: diagnostics.pending, color: DirectionBColor.inkPrimary)
                        DiagnosticRow(
                            title: "Needs review",
                            value: diagnostics.needsReview,
                            color: DirectionBColor.vermilion
                        )
                        DiagnosticRow(title: "Imported", value: diagnostics.imported, color: DirectionBColor.green)
                        DiagnosticRow(
                            title: "Rejected safely",
                            value: diagnostics.rejected,
                            color: DirectionBColor.inkMuted
                        )
                        DiagnosticRow(
                            title: "Duplicates",
                            value: diagnostics.duplicates,
                            color: DirectionBColor.inkMuted
                        )
                    }
                    .padding(14)
                }
            }
        }
    }

    private var aboutSection: some View {
        settingsSection("ABOUT") {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("Pocket Financer")
                        .font(DirectionBFont.cardTitle)
                        .foregroundStyle(DirectionBColor.inkPrimary)
                    Spacer(minLength: 8)
                    Text("v\(appVersion)")
                        .font(DirectionBFont.monoSmall)
                        .foregroundStyle(DirectionBColor.inkMuted)
                }

                Text(
                    "Local-first financial ledger. Extraction and storage stay on this device. Minimum iOS 26.0."
                )
                .font(DirectionBFont.caption)
                .foregroundStyle(DirectionBColor.inkMuted)
                .fixedSize(horizontal: false, vertical: true)
            }
            .padding(14)
        }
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
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0.1.0"
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "1"
        return "\(version) (\(build))"
    }

    private func retrySavedAlerts() async {
        guard primaryCurrencyState.confirmedCode != nil else {
            resultMessage = "Confirm a primary currency before processing saved alerts."
            return
        }
        retrying = true
        defer { retrying = false }
        let before = LocalDataService(context: modelContext).diagnostics()
        let sessionToken = liveEngine?.beginSession()
        let retriedCount = RetryCountBox()
        let task = Task { @MainActor in
            let service = AlertIngestionService(
                context: modelContext,
                liveObserver: liveEngine?.makeIngestionObserver(sessionToken: sessionToken)
            )
            retriedCount.value = await service.processPending(limit: 20, includeNeedsReview: true)
        }
        if let sessionToken {
            liveEngine?.registerTask(task, for: sessionToken)
        }
        await withTaskCancellationHandler {
            await task.value
        } onCancel: {
            task.cancel()
        }
        let retried = retriedCount.value
        if let sessionToken {
            liveEngine?.finishSession(sessionToken)
        }
        let after = LocalDataService(context: modelContext).diagnostics()
        resultMessage = Self.retryStatusMessage(retried: retried, before: before, after: after)
        await DailySyncNotificationManager.refreshDailySchedule(
            pendingCount: AlertIngestionService.pendingAlertCount(in: modelContext)
        )
    }

    nonisolated static func retryStatusMessage(
        retried: Int,
        before: StorageDiagnostic,
        after: StorageDiagnostic
    ) -> String {
        guard retried > 0 else {
            return "No saved alerts could be retried right now. "
                + "Check the on-device model status or review them directly in Transactions."
        }
        var parts = ["Retried \(retried) saved alert\(retried == 1 ? "" : "s") locally."]
        let newlyImported = max(0, after.imported - before.imported)
        let newlyRejected = max(0, after.rejected - before.rejected)
        if newlyImported > 0 {
            parts.append("\(newlyImported) imported.")
        }
        if newlyRejected > 0 {
            let noun = newlyRejected == 1 ? "non-transaction" : "non-transactions"
            parts.append("\(newlyRejected) cleared as \(noun).")
        }
        if after.needsReview > 0 {
            let verb = after.needsReview == 1 ? "needs" : "need"
            parts.append("\(after.needsReview) still \(verb) review.")
        }
        return parts.joined(separator: " ")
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
            "Allow local notifications so Pocket Financer can post count-only alerts after instant sync."
        case (.notDetermined, _):
            "Allow local notifications so Pocket Financer can post your daily Sync Now reminder."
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
            resultMessage = "All local Pocket Financer data was erased."
        } catch {
            resultMessage = "The local data could not be completely erased. Please try again."
        }
    }
}

private final class RetryCountBox {
    var value = 0
}

private struct DiagnosticRow: View {
    let title: String
    let value: Int
    let color: Color

    var body: some View {
        HStack {
            Text(title)
                .font(DirectionBFont.caption)
                .foregroundStyle(DirectionBColor.inkMuted)
            Spacer(minLength: 8)
            Text(value, format: .number)
                .font(DirectionBFont.monoSmall)
                .foregroundStyle(color)
                .monospacedDigit()
        }
    }
}

struct AutomationSetupView: View {
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                sectionCard("1 · APPLE PAY (RECOMMENDED · INSTANT)") {
                    VStack(alignment: .leading, spacing: 12) {
                        Label("Zero-AI background logging on every Wallet tap", systemImage: "creditcard.and.123")
                            .font(DirectionBFont.bodyMedium)
                            .foregroundStyle(DirectionBColor.green)

                        AutomationStep(number: 1, text: "Open Shortcuts → Automation → New Automation → Transaction.")
                        AutomationStep(
                            number: 2,
                            text:
                                "Select your Apple Wallet cards/passes, choose Run Immediately, "
                                + "and open a New Blank Automation."
                        )
                        AutomationStep(
                            number: 3,
                            text: "Add Pocket Financer → Import Wallet Transaction."
                        )
                        AutomationStep(
                            number: 4,
                            text:
                                "Map Amount → Shortcut Input Amount, Counterparty / Merchant → Merchant, "
                                + "and Card or Pass → Card or Pass."
                        )
                    }
                    .padding(14)
                }

                sectionCard("2 · iOS 26 APP NOTIFICATIONS (GLOBAL & UPI)") {
                    VStack(alignment: .leading, spacing: 12) {
                        Label("Google Pay, PhonePe, Revolut, Monzo, Chase & Mail", systemImage: "bell.badge")
                            .font(DirectionBFont.bodyMedium)
                            .foregroundStyle(DirectionBColor.vermilion)

                        AutomationStep(
                            number: 1,
                            text: "In Shortcuts → Automation, tap New Automation → Notification (iOS 26+)."
                        )
                        AutomationStep(
                            number: 2,
                            text:
                                "Select your banking, wallet, or UPI apps. Do NOT select Pocket Financer "
                                + "to avoid feedback loops."
                        )
                        AutomationStep(
                            number: 3,
                            text: "Choose Run Immediately, then add Pocket Financer → Import Transaction Alert."
                        )
                        AutomationStep(
                            number: 4,
                            text:
                                "Map Message Body → Notification Body, Notification Title → Title, "
                                + "and Source Application → App Name."
                        )
                    }
                    .padding(14)
                }

                sectionCard("3 · OPTIONAL BANK SMS (MESSAGE TRIGGER)") {
                    VStack(alignment: .leading, spacing: 12) {
                        Label("Optional — skip if your banks already send push alerts", systemImage: "message")
                            .font(DirectionBFont.bodyMedium)
                            .foregroundStyle(DirectionBColor.inkPrimary)

                        AutomationStep(
                            number: 1,
                            text:
                                "Create a Message automation with Message Contains set to a currency or verb "
                                + "(e.g. Rs, INR, ₹, debited, or USD). Leave Sender empty and choose Run Immediately."
                        )
                        AutomationStep(
                            number: 2,
                            text:
                                "Add Import Transaction Alert, set Message Body to Shortcut Input → Content once, "
                                + "and leave Sender / Received At / Source Application blank."
                        )

                        Text(
                            "When both a Wallet/App alert and a Bank SMS arrive for the same payment, "
                                + "Pocket Financer merges them locally with zero double counting."
                        )
                        .font(DirectionBFont.caption)
                        .foregroundStyle(DirectionBColor.inkMuted)
                        .padding(.top, 4)
                    }
                    .padding(14)
                }

                sectionCard("OPEN SHORTCUTS") {
                    VStack(alignment: .leading, spacing: 10) {
                        ShortcutsLink()
                            .shortcutsLinkStyle(.automaticOutline)

                        if let shortcutsURL = URL(string: "shortcuts://") {
                            Link(destination: shortcutsURL) {
                                Label("Launch Shortcuts", systemImage: "arrow.up.forward.app")
                                    .font(DirectionBFont.monoSmall)
                                    .foregroundStyle(DirectionBColor.vermilion)
                            }
                        }
                    }
                    .padding(14)
                }

                sectionCard("SYNTHETIC TEST ALERT") {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(ManualAlertImportView.sample)
                            .font(DirectionBFont.monoToken)
                            .foregroundStyle(DirectionBColor.inkPrimary)
                            .textSelection(.enabled)
                        Text("Never place a real account alert in screenshots, issues, or source control.")
                            .font(DirectionBFont.caption)
                            .foregroundStyle(DirectionBColor.inkMuted)
                    }
                    .padding(14)
                }
            }
            .padding(16)
        }
        .directionBCanvas()
        .navigationTitle("Automation Setup")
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

private struct PrivacyDetailsView: View {
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                sectionCard("LOCAL PROCESSING") {
                    VStack(alignment: .leading, spacing: 10) {
                        Label("Apple Foundation Models runs on device", systemImage: "apple.intelligence")
                        Label("No network client or analytics SDK", systemImage: "network.slash")
                        Label("No CloudKit transaction sync", systemImage: "icloud.slash")
                    }
                    .font(DirectionBFont.bodyMedium)
                    .foregroundStyle(DirectionBColor.inkPrimary)
                    .padding(14)
                }

                sectionCard("AUTOMATIC SAVING AND REVIEW") {
                    Text(
                        "Valid transaction alerts for accounts you have already confirmed are saved automatically "
                            + "on this iPhone. Alerts with unrecognized or ambiguous accounts, possible duplicates "
                            + "within 5 minutes, or incomplete extractions wait in Needs Review."
                    )
                    .font(DirectionBFont.caption)
                    .foregroundStyle(DirectionBColor.inkMuted)
                    .padding(14)
                }

                sectionCard("EVIDENCE AND TOMBSTONES") {
                    Text(
                        "Confirmed transactions keep their local alert evidence attached so you can audit extractions. "
                            + "Alerts excluded by the local prefilter, classified as non-transactions by the model, "
                            + "or rejected by you in Review erase their raw message body, sender, and model artifacts "
                            + "into body-free tombstones."
                    )
                    .font(DirectionBFont.caption)
                    .foregroundStyle(DirectionBColor.inkMuted)
                    .padding(14)
                }

                sectionCard("DEVICE PROTECTION") {
                    Text(
                        "The database is excluded from device backup and protected until the first device unlock "
                            + "after reboot, allowing Shortcuts to save alerts while locked."
                    )
                    .font(DirectionBFont.caption)
                    .foregroundStyle(DirectionBColor.inkMuted)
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
