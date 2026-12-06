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
        switch response.actionIdentifier {
        case DailySyncNotificationManager.syncNowActionIdentifier:
            _ = await AlertSyncCoordinator.shared.runBackgroundNotificationSync()
        case UNNotificationDefaultActionIdentifier:
            AlertSyncCoordinator.shared.requestForegroundSyncOnOpen()
        default:
            break
        }
    }
}

enum AppPreferenceKey {
    nonisolated static let completedOnboarding = "onboarding.completed.v1"
}
