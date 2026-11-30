import Foundation
import UserNotifications

/// Notificaciones locales: alerta de intruso (con botones Aceptar / Rechazar)
/// y recordatorios de pago de suscripciones.
final class NotificationService: NSObject, UNUserNotificationCenterDelegate {
    static let shared = NotificationService()

    nonisolated static let intruderCategory = "INTRUDER"
    nonisolated static let acceptAction = "ACCEPT"
    nonisolated static let rejectAction = "REJECT"
    private nonisolated static let photoKey = "photoID"

    /// Se llama cuando el usuario toca Aceptar/Rechazar en la notificación (`true` = aceptar).
    var onDecision: ((UUID, Bool) -> Void)?
    /// Se llama cuando el usuario toca la notificación (abre la alerta en la app).
    var onOpenAlert: (() -> Void)?

    private let center = UNUserNotificationCenter.current()

    func configure() {
        center.delegate = self
        let accept = UNNotificationAction(identifier: Self.acceptAction, title: "Aceptar", options: [.authenticationRequired])
        let reject = UNNotificationAction(identifier: Self.rejectAction, title: "Rechazar", options: [.destructive, .authenticationRequired])
        let category = UNNotificationCategory(identifier: Self.intruderCategory, actions: [accept, reject], intentIdentifiers: [])
        center.setNotificationCategories([category])
    }

    func requestAuthorization() async {
        _ = try? await center.requestAuthorization(options: [.alert, .sound, .badge])
    }

    func notifyIntruder(photoID: UUID, macName: String) {
        let content = UNMutableNotificationContent()
        content.title = "Alguien entró a tu Mac"
        content.body = "El rostro no coincide con Dueño ni Familia. \(macName) quedó bloqueada. Toca para decidir."
        content.sound = .defaultCritical
        content.categoryIdentifier = Self.intruderCategory
        content.userInfo = [Self.photoKey: photoID.uuidString]
        content.interruptionLevel = .timeSensitive
        let request = UNNotificationRequest(identifier: "intruder-\(photoID.uuidString)", content: content, trigger: nil)
        center.add(request)
    }

    /// Programa un aviso mensual 3 días antes del día de pago de cada suscripción.
    func scheduleReminders(for subscriptions: [Subscription]) {
        let ids = subscriptions.map { "sub-\($0.id.uuidString)" }
        center.getPendingNotificationRequests { [center] pending in
            let stale = pending.map(\.identifier).filter { $0.hasPrefix("sub-") && !ids.contains($0) }
            center.removePendingNotificationRequests(withIdentifiers: stale)
        }
        for sub in subscriptions {
            let content = UNMutableNotificationContent()
            content.title = "Pago de \(sub.name) en 3 días"
            content.body = "Se cobrarán \(Money.format(sub.amount)) el día \(sub.day) de tu cuenta monetaria."
            content.sound = .default
            var comps = DateComponents()
            comps.day = ((sub.day - 4 + 30) % 30) + 1 // 3 días antes, dando la vuelta al mes
            comps.hour = 9
            let trigger = UNCalendarNotificationTrigger(dateMatching: comps, repeats: true)
            center.add(UNNotificationRequest(identifier: "sub-\(sub.id.uuidString)", content: content, trigger: trigger))
        }
    }

    // MARK: - UNUserNotificationCenterDelegate

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        [.banner, .sound, .list]
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse
    ) async {
        let action = response.actionIdentifier
        let idString = response.notification.request.content.userInfo[Self.photoKey] as? String
        await MainActor.run {
            guard let idString, let id = UUID(uuidString: idString) else { return }
            switch action {
            case Self.acceptAction: self.onDecision?(id, true)
            case Self.rejectAction: self.onDecision?(id, false)
            default: self.onOpenAlert?()
            }
        }
    }
}
