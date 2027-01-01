import BackgroundTasks
import UserNotifications

final class NotificationService: NSObject, UNUserNotificationCenterDelegate {
    static let shared = NotificationService()

    /// 通知被点击时通过 NotificationCenter 广播，AppModel 据此打开对应设备或监控页。
    static let tapNotification = Notification.Name("FirmwareRadar.notificationTap")

    /// 冷启动时 AppModel 可能还没开始监听，先暂存一次点击负载。
    private var pendingPayload: [String: String]?

    func consumePendingPayload() -> [String: String]? {
        defer { pendingPayload = nil }
        return pendingPayload
    }

    private override init() {
        super.init()
    }

    func authorizationStatus() async -> UNAuthorizationStatus {
        await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
    }

    func requestAuthorization() async -> Bool {
        (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .badge, .sound])) ?? false
    }

    func send(events: [SigningEvent]) {
        guard !events.isEmpty else { return }
        let content = UNMutableNotificationContent()
        content.title = events.count == 1 ? events[0].eventKind.title : "发现 \(events.count) 条固件动态"
        if events.count == 1, let event = events.first {
            content.body = "\(event.deviceName) · \(event.kind.title) \(event.version) (\(event.build))"
            content.userInfo = ["deviceID": event.deviceID]
        } else {
            content.body = events.prefix(2).map { "\($0.deviceName) \($0.version)：\($0.eventKind.title)" }.joined(separator: "\n")
            content.userInfo = ["section": "monitor"]
        }
        content.sound = .default
        content.threadIdentifier = "firmware-signing"
        let request = UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil)
        UNUserNotificationCenter.current().add(request)
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler([.banner, .sound])
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        let info = response.notification.request.content.userInfo
        var payload: [String: String] = [:]
        if let deviceID = info["deviceID"] as? String { payload["deviceID"] = deviceID }
        if let section = info["section"] as? String { payload["section"] = section }

        if !payload.isEmpty {
            pendingPayload = payload
            DispatchQueue.main.async {
                NotificationCenter.default.post(name: Self.tapNotification, object: nil, userInfo: payload)
            }
        }
        completionHandler()
    }
}

enum BackgroundRefreshCoordinator {
    static let identifier = "com.firmwareRadar.refresh"

    static func schedule(after interval: TimeInterval) {
        BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: identifier)
        let request = BGAppRefreshTaskRequest(identifier: identifier)
        request.earliestBeginDate = Date().addingTimeInterval(max(900, interval))
        do {
            try BGTaskScheduler.shared.submit(request)
        } catch {
            print("Unable to schedule firmware refresh: \(error.localizedDescription)")
        }
    }

    static func cancel() {
        BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: identifier)
    }
}
