import SwiftData
import SwiftUI

struct AppRootView: View {
    @AppStorage(AppPreferenceKey.completedOnboarding) private var completedOnboarding = false
    @PrimaryCurrencyState private var primaryCurrency
    @Environment(\.modelContext) private var modelContext
    @Environment(\.scenePhase) private var scenePhase
    @State private var liveEngine = LiveEngineCoordinator()
    @State private var syncCoordinator = AlertSyncCoordinator.shared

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
            .environment(syncCoordinator)

            if scenePhase != .active {
                PrivacyShieldView()
                    .zIndex(100)
            }
        }
        .sheet(isPresented: $liveEngine.isInspectorPresented) {
            LiveEngineInspectorSheet(liveEngine: liveEngine)
        }
        .onAppear {
            if scenePhase == .active {
                handleSceneBecameActive()
            } else {
                syncCoordinator.handleSceneDidLeaveActive()
            }
        }
        .onChange(of: scenePhase) { _, newPhase in
            if newPhase != .active {
                syncCoordinator.handleSceneDidLeaveActive()
            }
            if newPhase == .background {
                Task { await refreshDailyNotificationSchedule() }
            }
            if newPhase == .active {
                handleSceneBecameActive()
            }
        }
        .onChange(of: syncCoordinator.pendingNotificationLaunchSync) { _, isPending in
            if isPending {
                startPendingNotificationLaunchSyncIfNeeded()
            }
        }
        .onChange(of: completedOnboarding) { _, _ in
            startPendingNotificationLaunchSyncIfNeeded()
        }
        .onChange(of: primaryCurrency.confirmedCode) { _, _ in
            startPendingNotificationLaunchSyncIfNeeded()
        }
    }

    private func handleSceneBecameActive() {
        syncCoordinator.handleSceneDidBecomeActive(
            context: modelContext,
            liveEngine: liveEngine,
            completedOnboarding: completedOnboarding,
            confirmedPrimaryCurrency: primaryCurrency.confirmedCode
        )
    }

    private func startPendingNotificationLaunchSyncIfNeeded() {
        guard
            PendingAlertDrainPolicy.shouldStartForegroundSync(
                completedOnboarding: completedOnboarding,
                scenePhase: scenePhase,
                confirmedPrimaryCurrency: primaryCurrency.confirmedCode,
                isExplicitSyncRequest: syncCoordinator.pendingNotificationLaunchSync
            ),
            syncCoordinator.consumeNotificationLaunchSync()
        else { return }
        syncCoordinator.startForegroundSync(context: modelContext, liveEngine: liveEngine)
    }

    private func refreshDailyNotificationSchedule() async {
        let pendingCount = AlertIngestionService.pendingAlertCount(in: modelContext)
        await DailySyncNotificationManager.refreshDailySchedule(pendingCount: pendingCount)
    }
}

struct PrivacyShieldView: View {
    var body: some View {
        ZStack {
            DirectionBColor.canvas
                .ignoresSafeArea()

            VStack(spacing: 14) {
                RamsCounterbalanceMark(size: 56, showsBackground: false)
                Text("StillCent")
                    .font(DirectionBFont.screenTitle)
                    .foregroundStyle(DirectionBColor.inkPrimary)
                Label("Protected while inactive", systemImage: "lock.fill")
                    .font(DirectionBFont.monoSmall)
                    .foregroundStyle(DirectionBColor.inkMuted)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("StillCent is protected while inactive")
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
    nonisolated static let autoDrainsOnAppOpen = false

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

    nonisolated static func shouldStartForegroundSync(
        completedOnboarding: Bool,
        scenePhase: ScenePhase,
        confirmedPrimaryCurrency: String?,
        isExplicitSyncRequest: Bool
    ) -> Bool {
        isExplicitSyncRequest
            && mayDrain(
                completedOnboarding: completedOnboarding,
                scenePhase: scenePhase,
                confirmedPrimaryCurrency: confirmedPrimaryCurrency
            )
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

enum AppTab: String, CaseIterable, Identifiable, Sendable {
    case home
    case transactions
    case settings

    var id: String { rawValue }

    var title: String {
        switch self {
        case .home:
            "Home"
        case .transactions:
            "Transactions"
        case .settings:
            "Settings"
        }
    }

    func systemImage(isSelected: Bool) -> String {
        switch self {
        case .home:
            isSelected ? "square.grid.2x2.fill" : "square.grid.2x2"
        case .transactions:
            isSelected ? "list.bullet.rectangle.portrait.fill" : "list.bullet.rectangle.portrait"
        case .settings:
            isSelected ? "gearshape.fill" : "gearshape"
        }
    }
}

private struct MainTabView: View {
    @State private var selectedTab: AppTab = .home
    @State private var timelineJumpDay: HeatmapDayKey?
    @State private var timelineCounterpartyJump: String?
    @State private var timelineAccountLabelJump: String?
    @Query private var reviewTransactions: [Transaction]
    @Query private var reviewAlerts: [InboxAlert]

    init() {
        #if DEBUG
            if ProcessInfo.processInfo.arguments.contains("--ui-testing-tab-settings") {
                _selectedTab = State(initialValue: .settings)
            }
        #endif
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
        TabView(selection: $selectedTab) {
            Tab(
                AppTab.home.title,
                systemImage: AppTab.home.systemImage(isSelected: selectedTab == .home),
                value: .home
            ) {
                HomeView(
                    onOpenTimeline: { jumpDay in
                        timelineCounterpartyJump = nil
                        timelineAccountLabelJump = nil
                        timelineJumpDay = jumpDay
                        selectedTab = .transactions
                    },
                    onOpenReviewQueue: {
                        timelineJumpDay = nil
                        timelineCounterpartyJump = nil
                        timelineAccountLabelJump = nil
                        selectedTab = .transactions
                    },
                    onOpenCounterpartyFilter: { counterparty in
                        timelineJumpDay = nil
                        timelineAccountLabelJump = nil
                        timelineCounterpartyJump = counterparty
                        selectedTab = .transactions
                    },
                    onOpenAccountFilter: { accountLabel in
                        timelineJumpDay = nil
                        timelineCounterpartyJump = nil
                        timelineAccountLabelJump = accountLabel
                        selectedTab = .transactions
                    }
                )
            }

            Tab(
                AppTab.transactions.title,
                systemImage: AppTab.transactions.systemImage(isSelected: selectedTab == .transactions),
                value: .transactions
            ) {
                TransactionsView(
                    timelineJumpDay: $timelineJumpDay,
                    timelineCounterpartyJump: $timelineCounterpartyJump,
                    timelineAccountLabelJump: $timelineAccountLabelJump
                )
            }
            .badge(reviewCount > 0 ? reviewCount : 0)

            Tab(
                AppTab.settings.title,
                systemImage: AppTab.settings.systemImage(isSelected: selectedTab == .settings),
                value: .settings
            ) {
                SettingsView()
            }
        }
        .tint(DirectionBColor.vermilion)
        .tabBarMinimizeBehavior(.onScrollDown)
        .onChange(of: selectedTab) { _, newTab in
            if newTab != .transactions {
                timelineJumpDay = nil
                timelineCounterpartyJump = nil
                timelineAccountLabelJump = nil
            }
        }
        .accessibilityIdentifier("main-tab-view")
    }
}
