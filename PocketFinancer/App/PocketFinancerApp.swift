import SwiftUI
import UIKit
import UserNotifications

@main
struct PocketFinancerApp: App {
    @UIApplicationDelegateAdaptor(PocketFinancerAppDelegate.self) private var appDelegate

    var body: some Scene {
        WindowGroup {
            StoreBootstrapView()
        }
    }
}

final class PocketFinancerAppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        DailySyncNotificationManager.registerCategories()
        return true
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        [.banner, .list, .sound]
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse
    ) async {
        await handleNotificationResponse(
            actionIdentifier: response.actionIdentifier,
            categoryIdentifier: response.notification.request.content.categoryIdentifier
        )
    }

    func handleNotificationResponse(
        actionIdentifier: String,
        categoryIdentifier: String,
        coordinator: AlertSyncCoordinator = .shared,
        runBackgroundSync: (() async -> PendingProcessingSummary?)? = nil
    ) async {
        switch actionIdentifier {
        case DailySyncNotificationManager.syncNowActionIdentifier:
            if let runBackgroundSync {
                _ = await runBackgroundSync()
            } else {
                _ = await coordinator.runBackgroundNotificationSync()
            }
        case UNNotificationDefaultActionIdentifier:
            if categoryIdentifier == DailySyncNotificationManager.categoryIdentifier {
                coordinator.requestForegroundSyncOnOpen()
            }
        default:
            break
        }
    }
}

enum AppPreferenceKey {
    nonisolated static let completedOnboarding = "onboarding.completed.v1"
}
