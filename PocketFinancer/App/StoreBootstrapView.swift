import SwiftData
import SwiftUI

enum StoreBootstrapState {
    case loading
    case ready(AppDatabase)
    case unavailable(AppDatabaseStartupFailure)
}

@MainActor
struct StoreBootstrapView: View {
    @AppAppearanceState private var appearance
    @State private var state: StoreBootstrapState = .loading
    private let openDatabase: @MainActor @Sendable () async throws -> AppDatabase

    init() {
        self.init(openDatabase: Self.openProductionDatabase)
    }

    init(openDatabase: @escaping @MainActor @Sendable () async throws -> AppDatabase) {
        self.openDatabase = openDatabase
    }

    var body: some View {
        Group {
            switch state {
            case .loading:
                LocalStoreLoadingView()
                    .task {
                        await load()
                    }
            case .ready(let database):
                AppRootView()
                    .modelContainer(database.container)
            case .unavailable(let failure):
                LocalStoreUnavailableView(failure: failure) {
                    state = .loading
                }
            }
        }
        .preferredColorScheme(appearance.preferredColorScheme)
    }

    private func load() async {
        let nextState = await Self.load(using: openDatabase)
        guard !Task.isCancelled else { return }
        state = nextState
    }

    private static func load(
        using openDatabase: @MainActor @Sendable () async throws -> AppDatabase
    ) async -> StoreBootstrapState {
        do {
            let database = try await openDatabase()
            await prepareForUITesting(database)
            return .ready(database)
        } catch let failure as AppDatabaseStartupFailure {
            return .unavailable(failure)
        } catch {
            return .unavailable(
                AppDatabaseStartupFailure(classifying: error, phase: .openingStore)
            )
        }
    }

    private static func openProductionDatabase() async throws -> AppDatabase {
        #if DEBUG
            if ProcessInfo.processInfo.arguments.contains("--ui-testing-store-unavailable") {
                throw AppDatabaseStartupFailure(
                    kind: .unrecognizedStoreModel,
                    diagnosticCode: "NSCocoaErrorDomain/134504"
                )
            }
            if ProcessInfo.processInfo.arguments.contains("--ui-testing-hold-store-open") {
                try await Task.sleep(for: .seconds(300))
            }
        #endif
        return try await AppDatabase.openShared()
    }

    private static func prepareForUITesting(_ database: AppDatabase) async {
        #if DEBUG
            let arguments = ProcessInfo.processInfo.arguments
            guard arguments.contains("--ui-testing-reset") else { return }
            UserDefaults.standard.set(false, forKey: AppPreferenceKey.completedOnboarding)
            PrimaryCurrencySettings.reset()
            ExtractionValidationSettings.reset()
            AppearanceSettings.reset()
            AlertProcessingSettings.reset()
            AlertSyncCoordinator.shared.reset()
            DailySyncNotificationManager.clearAllSyncNotifications()
            try? LocalDataService(context: database.container.mainContext).eraseAll()
            if arguments.contains("--ui-testing-seed-pending-alert") {
                let service = AlertIngestionService(context: database.container.mainContext)
                _ = try? service.enqueue(
                    body: ManualAlertImportView.sample,
                    sender: "SYNTH-BANK",
                    receivedAt: .now,
                    sourceApplication: "Messages",
                    origin: .shortcut
                )
            }
            if arguments.contains("--ui-testing-seed-review-alert")
                || arguments.contains("--ui-testing-seed-two-review-alerts")
            {
                let hadConfirmedCurrency = PrimaryCurrencySettings.confirmedCode != nil
                if !hadConfirmedCurrency {
                    PrimaryCurrencySettings.confirm("INR")
                }
                let service = AlertIngestionService(context: database.container.mainContext)
                if arguments.contains("--ui-testing-seed-two-review-alerts") {
                    _ = try? await service.ingest(
                        body: "ICICI Bank: Rs.250.00 debited from card XX4321 on 06-08-2026 at Coffee House.",
                        sender: "AX-ICICIB",
                        receivedAt: .now.addingTimeInterval(-60),
                        sourceApplication: "Messages",
                        origin: .shortcut
                    )
                }
                _ = try? await service.ingest(
                    body: ManualAlertImportView.sample,
                    sender: "AX-HDFCBK",
                    receivedAt: .now,
                    sourceApplication: "Messages",
                    origin: .shortcut
                )
                if !hadConfirmedCurrency {
                    PrimaryCurrencySettings.reset()
                }
            }
        #endif
    }
}

struct LocalStoreLoadingView: View {
    var body: some View {
        VStack(spacing: 18) {
            RamsCounterbalanceMark(size: 52, showsBackground: false)

            VStack(spacing: 8) {
                Text("Opening protected local data")
                    .font(DirectionBFont.screenTitle)
                    .foregroundStyle(DirectionBColor.inkPrimary)
                    .multilineTextAlignment(.center)
                    .accessibilityIdentifier("store-loading-title")

                Text("Keep this iPhone unlocked while Pocket Financer safely opens its on-device store.")
                    .font(DirectionBFont.body)
                    .foregroundStyle(DirectionBColor.inkMuted)
                    .multilineTextAlignment(.center)
            }

            ProgressView()
                .controlSize(.large)
                .tint(DirectionBColor.vermilion)
                .accessibilityLabel("Opening local store")
        }
        .padding(32)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .directionBCanvas()
    }
}

struct LocalStoreUnavailableView: View {
    let failure: AppDatabaseStartupFailure
    let retry: () -> Void

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    VStack(alignment: .leading, spacing: 12) {
                        Image(systemName: "externaldrive.badge.exclamationmark")
                            .font(.system(size: 44, weight: .semibold))
                            .foregroundStyle(DirectionBColor.vermilion)
                            .accessibilityHidden(true)

                        Text("Local store unavailable")
                            .font(DirectionBFont.screenTitle)
                            .foregroundStyle(DirectionBColor.inkPrimary)
                            .accessibilityIdentifier("store-unavailable-title")

                        Text(
                            "Pocket Financer could not open its local database. It did not delete, reset, "
                                + "or replace the existing store. Imports are paused."
                        )
                        .font(DirectionBFont.body)
                        .foregroundStyle(DirectionBColor.inkMuted)
                        .accessibilityIdentifier("store-unavailable-preservation-message")
                    }

                    VStack(alignment: .leading, spacing: 8) {
                        Text(failureTitle)
                            .font(DirectionBFont.cardTitle)
                            .foregroundStyle(DirectionBColor.inkPrimary)
                        Text(failureDetail)
                            .font(DirectionBFont.body)
                            .foregroundStyle(DirectionBColor.inkMuted)

                        DirectionBHairlineRule()
                            .padding(.vertical, 4)

                        LabeledContent("Safe code", value: failure.safeCode)
                            .font(DirectionBFont.monoSmall)
                        LabeledContent("System diagnostic", value: failure.diagnosticCode)
                            .font(DirectionBFont.monoSmall)
                    }
                    .directionBCard(padding: 16, cornerRadius: DirectionBRadius.card)

                    Button(action: retry) {
                        Label("Retry Local Store", systemImage: "arrow.clockwise")
                            .font(DirectionBFont.bodyMedium)
                            .foregroundStyle(DirectionBColor.canvas)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 12)
                            .background(
                                DirectionBColor.inkPrimary,
                                in: RoundedRectangle(cornerRadius: DirectionBRadius.row, style: .continuous)
                            )
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("retry-local-store")

                    Label(
                        "Do not delete Pocket Financer if this store contains data you need. "
                            + "Deleting the app also deletes its local data.",
                        systemImage: "exclamationmark.shield"
                    )
                    .font(DirectionBFont.caption)
                    .foregroundStyle(DirectionBColor.inkMuted)
                }
                .padding(24)
                .frame(maxWidth: 620, alignment: .leading)
            }
            .directionBCanvas()
            .navigationTitle("Pocket Financer")
            .navigationBarTitleDisplayMode(.inline)
        }
    }

    private var failureTitle: String {
        switch failure.kind {
        case .unrecognizedStoreModel:
            "Store version not recognized"
        case .newerStoreVersion:
            "Newer app version required"
        case .protectedDataUnavailable:
            "Protected data is unavailable"
        case .fileProtectionFailed:
            "Storage protection could not be verified"
        case .storeOpenFailed:
            "Local database could not be opened"
        }
    }

    private var failureDetail: String {
        switch failure.kind {
        case .unrecognizedStoreModel:
            "This store comes from a version Pocket Financer cannot safely identify. It was left in place for recovery."
        case .newerStoreVersion:
            "This store was created by a newer version of Pocket Financer. Install that version before retrying."
        case .protectedDataUnavailable:
            "Unlock this iPhone after restarting it, then retry. The existing store was left in place."
        case .fileProtectionFailed:
            "Pocket Financer paused access because it could not verify the required on-device file protection."
        case .storeOpenFailed:
            "The existing store was left in place. Retry once the device has enough free space "
                + "and protected data is available."
        }
    }
}
