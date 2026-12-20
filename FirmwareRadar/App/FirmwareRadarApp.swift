import SwiftUI
import UserNotifications

@main
struct FirmwareRadarApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var model = AppModel()
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage("appearance") private var appearance = AppTheme.system
    @AppStorage("accent") private var accent = AccentChoice.indigo

    init() {
        UNUserNotificationCenter.current().delegate = NotificationService.shared
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(model)
                .environmentObject(DownloadManager.shared)
                .tint(accent.color)
                .preferredColorScheme(appearance.colorScheme)
                .onChange(of: scenePhase) { _, phase in
                    switch phase {
                    case .active:
                        model.updateBackgroundSchedule()
                        Task {
                            await model.bootstrap()
                            if model.monitoringEnabled {
                                await model.refreshWatched(notify: false, force: false)
                            }
                        }
                    case .background:
                        model.updateBackgroundSchedule()
                    default:
                        break
                    }
                }
        }
        .backgroundTask(.appRefresh(BackgroundRefreshCoordinator.identifier)) {
            let monitoringEnabled = await model.monitoringEnabled
            if monitoringEnabled {
                await model.refreshWatched(notify: true)
            }
            await model.updateBackgroundSchedule()
        }
    }
}

final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(
        _ application: UIApplication,
        handleEventsForBackgroundURLSession identifier: String,
        completionHandler: @escaping () -> Void
    ) {
        DownloadManager.shared.captureBackgroundCompletion(identifier: identifier, completion: completionHandler)
    }
}
