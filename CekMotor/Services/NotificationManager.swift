import Foundation
import UIKit
import UserNotifications
import MotorCore

/// Notifikasi "Tadi naik NMAX?" dengan tombol Ya / Bukan (bisa dijawab dari layar kunci).
final class NotificationManager: NSObject, UNUserNotificationCenterDelegate {
    static let shared = NotificationManager()

    static let categoryID = "CM_TRIP_CONFIRM"
    static let actionYes = "CM_TRIP_YES"
    static let actionNo = "CM_TRIP_NO"

    /// Diisi aplikasi saat jalan; kalau nil (aplikasi dibangunkan di latar belakang), jawaban tetap tersimpan di antrean.
    @MainActor weak var model: AppModel?

    func register() {
        let center = UNUserNotificationCenter.current()
        center.delegate = self
        let yes = UNNotificationAction(identifier: Self.actionYes, title: "Ya, naik motor ini", options: [])
        let no = UNNotificationAction(identifier: Self.actionNo, title: "Bukan", options: [.destructive])
        let category = UNNotificationCategory(identifier: Self.categoryID, actions: [yes, no], intentIdentifiers: [],
                                              options: [.customDismissAction])
        let log = UNNotificationAction(identifier: ServiceReminderScheduler.actionLog, title: "Catat servis",
                                       options: [.foreground])
        let service = UNNotificationCategory(identifier: ServiceReminderScheduler.categoryID, actions: [log],
                                             intentIdentifiers: [], options: [])
        center.setNotificationCategories([category, service])
    }

    /// Minta izin notifikasi sekali. `granted` dipanggil di main thread setelah pengguna menjawab.
    func requestPermissionIfNeeded(granted: (@MainActor () -> Void)? = nil) {
        UNUserNotificationCenter.current().getNotificationSettings { settings in
            guard settings.authorizationStatus == .notDetermined else { return }
            UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge]) { ok, _ in
                guard ok, let granted else { return }
                DispatchQueue.main.async { MainActor.assumeIsolated { granted() } }
            }
        }
    }

    func notifyPending(_ trip: TripSummary, vehicleName: String) {
        let content = UNMutableNotificationContent()
        content.title = "Tadi naik \(vehicleName)?"
        content.body = "\(trip.title.isEmpty ? "Perjalanan" : trip.title) · \(Fmt.tripDistance(trip.distanceKm)) · \(Fmt.time(trip.startedAt)). Tekan lama untuk menjawab."
        content.sound = .default
        content.categoryIdentifier = Self.categoryID
        content.userInfo = ["tripID": trip.id.uuidString]
        content.threadIdentifier = "trip-confirm"
        let request = UNNotificationRequest(identifier: trip.id.uuidString, content: content, trigger: nil)
        UNUserNotificationCenter.current().add(request)
    }

    func clear(tripIDs: [UUID]) {
        let ids = tripIDs.map(\.uuidString)
        UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers: ids)
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: ids)
    }

    // MARK: UNUserNotificationCenterDelegate

    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .sound, .list])
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                withCompletionHandler completionHandler: @escaping () -> Void) {
        let info = response.notification.request.content.userInfo
        if response.notification.request.content.categoryIdentifier == ServiceReminderScheduler.categoryID {
            let componentID = (info["componentID"] as? String).flatMap(UUID.init(uuidString:))
            let vehicleID = (info["vehicleID"] as? String).flatMap(UUID.init(uuidString:))
            let wantsLog = response.actionIdentifier == ServiceReminderScheduler.actionLog
            Task { @MainActor in
                if let vehicleID { self.model?.select(vehicleID: vehicleID) }
                if let router = Router.shared, let componentID {
                    router.tab = .vehicle
                    if wantsLog { router.logServiceComponentID = componentID } else { router.focusComponentID = componentID }
                }
                completionHandler()
            }
            return
        }
        guard let raw = info["tripID"] as? String, let id = UUID(uuidString: raw) else {
            completionHandler()
            return
        }
        switch response.actionIdentifier {
        case Self.actionYes:
            PendingDecisionStore.record(tripID: id, confirmed: true)
        case Self.actionNo:
            PendingDecisionStore.record(tripID: id, confirmed: false)
        default:
            break // notifikasi diketuk biasa: aplikasi terbuka, kartu konfirmasi ada di tab Perjalanan
        }
        Task { @MainActor in
            self.model?.applyPendingDecisions()
            if response.actionIdentifier == UNNotificationDefaultActionIdentifier {
                Router.shared?.tab = .trips
            }
            completionHandler()
        }
    }
}

final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        NotificationManager.shared.register()
        return true
    }
}
