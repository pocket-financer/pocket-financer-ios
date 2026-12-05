import SwiftData
import SwiftUI

struct AppRootView: View {
    @AppStorage(AppPreferenceKey.completedOnboarding) private var completedOnboarding = false
    @PrimaryCurrencyState private var primaryCurrency
    @Environment(\.modelContext) private var modelContext
    @Environment(\.scenePhase) private var scenePhase
    @State private var liveEngine = LiveEngineCoordinator()

    private var drainTrigger: PendingAlertDrainTrigger {
        PendingAlertDrainPolicy.trigger(
            completedOnboarding: completedOnboarding,
            scenePhase: scenePhase,
            confirmedPrimaryCurrency: primaryCurrency.confirmedCode
        )
    }

    var body: some View {
        ZStack {
            Group {
                if completedOnboarding {
                    MainTabView()
                } else {
                    OnboardingView {
                        completedOnboarding = true
                    }
                }
            }
            .environment(liveEngine)

            if scenePhase != .active {
                PrivacyShieldView()
                    .zIndex(100)
            }
        }
        .sheet(isPresented: $liveEngine.isInspectorPresented) {
            LiveEngineInspectorSheet(liveEngine: liveEngine)
        }
        .task(id: drainTrigger) {
            guard drainTrigger.mayDrain else { return }

            // Commit the active scene before model discovery or inbox work can
            // occupy the main actor. Changing the task ID requests cancellation as
            // soon as the owner leaves the active scene or updates currency confirmation.
            await Task.yield()
            guard !Task.isCancelled, drainTrigger.mayDrain else { return }
            await drainPendingAlerts()
        }
    }

    private func drainPendingAlerts() async {
        guard drainTrigger.mayDrain else { return }
        let sessionToken = liveEngine.beginSession()
        let task = Task { @MainActor in
            let service = AlertIngestionService(
                context: modelContext,
                liveObserver: liveEngine.makeIngestionObserver(sessionToken: sessionToken)
            )
            // Process bounded batches until fewer than the requested limit complete.
            // Each operation is independently claimed/fenced, and scene cancellation
            // or user stop cancels the loop.
            while true {
                guard !Task.isCancelled, drainTrigger.mayDrain else { return }
                let completed = await service.processPending(limit: 8)
                if completed < 8 { return }
                await Task.yield()
            }
        }
        liveEngine.registerTask(task, for: sessionToken)
        await withTaskCancellationHandler {
            await task.value
        } onCancel: {
            task.cancel()
        }
        liveEngine.finishSession(sessionToken)
    }
}

struct PrivacyShieldView: View {
    var body: some View {
        ZStack {
            Color(.systemBackground)
                .ignoresSafeArea()

            VStack(spacing: 12) {
                Image(systemName: "lock.shield.fill")
                    .font(.system(size: 52, weight: .semibold))
                    .foregroundStyle(.tint)
                Text("Pocket Financer")
                    .font(.title2.bold())
                Label("Protected while inactive", systemImage: "lock.fill")
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Pocket Financer is protected while inactive")
        .accessibilityIdentifier("privacy-shield")
    }
}

struct PendingAlertDrainTrigger: Equatable, Hashable, Sendable {
    let completedOnboarding: Bool
    let isActiveScene: Bool
    let confirmedPrimaryCurrency: String?

    nonisolated var mayDrain: Bool {
        completedOnboarding && isActiveScene && confirmedPrimaryCurrency != nil
    }
}

enum PendingAlertDrainPolicy {
    nonisolated static func mayDrain(completedOnboarding: Bool, scenePhase: ScenePhase) -> Bool {
        completedOnboarding && scenePhase == .active
    }

    nonisolated static func mayDrain(
        completedOnboarding: Bool,
        scenePhase: ScenePhase,
        confirmedPrimaryCurrency: String?
    ) -> Bool {
        trigger(
            completedOnboarding: completedOnboarding,
            scenePhase: scenePhase,
            confirmedPrimaryCurrency: confirmedPrimaryCurrency
        ).mayDrain
    }

    nonisolated static func trigger(
        completedOnboarding: Bool,
        scenePhase: ScenePhase,
        confirmedPrimaryCurrency: String?
    ) -> PendingAlertDrainTrigger {
        PendingAlertDrainTrigger(
            completedOnboarding: completedOnboarding,
            isActiveScene: scenePhase == .active,
            confirmedPrimaryCurrency: PrimaryCurrencySettings.normalizedSupportedCode(
                confirmedPrimaryCurrency
            )
        )
    }
}

struct SensitiveSceneCoverModifier: ViewModifier {
    @Environment(\.scenePhase) private var scenePhase

    func body(content: Content) -> some View {
        ZStack {
            content
            if scenePhase != .active {
                PrivacyShieldView()
                    .zIndex(100)
            }
        }
    }
}

extension View {
    func sensitiveSceneCover() -> some View {
        modifier(SensitiveSceneCoverModifier())
    }
}

private struct MainTabView: View {
    @State private var selectedTab: AppTab = .home
    @State private var timelineJumpDay: HeatmapDayKey?
    @Query private var reviewTransactions: [Transaction]
    @Query private var reviewAlerts: [InboxAlert]

    init() {
        let needsReviewTxRaw = ReviewState.needsReview.rawValue
        let needsReviewAlertRaw = AlertStatus.needsReview.rawValue
        _reviewTransactions = Query(
            filter: #Predicate<Transaction> { $0.reviewStateRawValue == needsReviewTxRaw }
        )
        _reviewAlerts = Query(
            filter: #Predicate<InboxAlert> { $0.statusRawValue == needsReviewAlertRaw }
        )
    }

    private var reviewCount: Int {
        LiveEngineDeduplicator.reviewBadgeCount(
            reviewTransactionIDs: Set(reviewTransactions.map(\.id)),
            alerts: reviewAlerts.map { (status: $0.status, transactionID: $0.transactionID) }
        )
    }

    var body: some View {
        VStack(spacing: 0) {
            TabView(selection: $selectedTab) {
                Tab(
                    AppTab.home.title,
                    systemImage: AppTab.home.systemImage(isSelected: selectedTab == .home),
                    value: .home
                ) {
                    HomeView(
                        onOpenTimeline: { jumpDay in
                            timelineJumpDay = jumpDay
                            selectedTab = .transactions
                        },
                        onOpenReviewQueue: {
                            timelineJumpDay = nil
                            selectedTab = .transactions
                        }
                    )
                    .toolbarVisibility(.hidden, for: .tabBar)
                }

                Tab(
                    AppTab.transactions.title,
                    systemImage: AppTab.transactions.systemImage(isSelected: selectedTab == .transactions),
                    value: .transactions
                ) {
                    TransactionsView(timelineJumpDay: $timelineJumpDay)
                        .toolbarVisibility(.hidden, for: .tabBar)
                }

                Tab(
                    AppTab.settings.title,
                    systemImage: AppTab.settings.systemImage(isSelected: selectedTab == .settings),
                    value: .settings
                ) {
                    SettingsView()
                        .toolbarVisibility(.hidden, for: .tabBar)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .onChange(of: selectedTab) { _, newTab in
                if newTab != .transactions {
                    timelineJumpDay = nil
                }
            }

            DirectionBTabBar(selectedTab: $selectedTab, reviewCount: reviewCount)
        }
        .accessibilityIdentifier("main-tab-view")
    }
}
