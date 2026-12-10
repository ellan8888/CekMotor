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
        center.setNotificationCategories([category])
    }

    func requestPermissionIfNeeded() {
        UNUserNotificationCenter.current().getNotificationSettings { settings in
            guard settings.authorizationStatus == .notDetermined else { return }
            UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge]) { _, _ in }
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
