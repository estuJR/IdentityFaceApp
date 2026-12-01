import CloudKit
import Foundation
import UIKit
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
    /// Llegó una notificación push de iCloud con la app abierta.
    var onRemotePush: (() -> Void)?

    private let center = UNUserNotificationCenter.current()

    func configure() {
        center.delegate = self
        let accept = UNNotificationAction(identifier: Self.acceptAction, title: "Aceptar", options: [.authenticationRequired])
        let reject = UNNotificationAction(identifier: Self.rejectAction, title: "Rechazar", options: [.destructive, .authenticationRequired])
        let category = UNNotificationCategory(identifier: Self.intruderCategory, actions: [accept, reject], intentIdentifiers: [])
        center.setNotificationCategories([category])
    }

    func requestAuthorization() async {
        let granted = (try? await center.requestAuthorization(options: [.alert, .sound, .badge])) ?? false
        // Necesario para las notificaciones push de iCloud (alertas fuera de casa).
        if granted { UIApplication.shared.registerForRemoteNotifications() }
    }

    /// Id del intruso en una notificación local (`photoID`) o en una push de iCloud.
    nonisolated private static func eventID(from userInfo: [AnyHashable: Any]) -> UUID? {
        if let text = userInfo[photoKey] as? String { return UUID(uuidString: text) }
        if let push = CKNotification(fromRemoteNotificationDictionary: userInfo) as? CKQueryNotification {
            return push.faceAppEventID
        }
        return nil
    }

    func notifyIntruder(photoID: UUID, macName: String, photo: Data? = nil) {
        let content = UNMutableNotificationContent()
        content.title = "Alguien entró a tu Mac"
        content.body = "El rostro no coincide con Dueño ni Familia. \(macName) quedó bloqueada. Toca para decidir."
        content.sound = .defaultCritical
        content.categoryIdentifier = Self.intruderCategory
        content.userInfo = [Self.photoKey: photoID.uuidString]
        content.interruptionLevel = .timeSensitive
        if let photo {
            // La foto se ve en la notificación (iOS necesita un archivo).
            let url = FileManager.default.temporaryDirectory.appending(path: "intruso-\(photoID.uuidString).jpg")
            if (try? photo.write(to: url)) != nil,
               let attachment = try? UNNotificationAttachment(identifier: "foto", url: url, options: nil) {
                content.attachments = [attachment]
            }
        }
        Task { [center] in
            // Con el logo de FaceApp a la izquierda, igual que las alertas por iCloud.
            let branded = await NotificationBranding.branded(content)
            let request = UNNotificationRequest(identifier: "intruder-\(photoID.uuidString)", content: branded, trigger: nil)
            try? await center.add(request)
        }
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
            content.body = "Se cobrarán \(sub.formatted) el día \(sub.day) de tu tarjeta."
            content.sound = .default
            var comps = DateComponents()
            comps.day = ((sub.day - 4 + 30) % 30) + 1 // 3 días antes, dando la vuelta al mes
            comps.hour = 9
            let trigger = UNCalendarNotificationTrigger(dateMatching: comps, repeats: true)
            center.add(UNNotificationRequest(identifier: "sub-\(sub.id.uuidString)", content: content, trigger: trigger))
        }
    }

    // MARK: - UNUserNotificationCenterDelegate

    // Versiones con "completionHandler" (no async): la versión async llama al sistema fuera del hilo
    // principal y la app se cerraba al tocar la notificación.
    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        let isCloudPush = notification.request.content.userInfo["ck"] != nil
        DispatchQueue.main.async {
            MainActor.assumeIsolated {
                if isCloudPush {
                    // Push de iCloud con la app abierta: la app muestra su propio aviso al leer el evento.
                    self.onRemotePush?()
                    completionHandler([])
                } else {
                    completionHandler([.banner, .sound, .list])
                }
            }
        }
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        let action = response.actionIdentifier
        let eventID = Self.eventID(from: response.notification.request.content.userInfo)
        DispatchQueue.main.async {
            MainActor.assumeIsolated {
                defer { completionHandler() }
                guard let id = eventID else { self.onOpenAlert?(); return }
                switch action {
                case Self.acceptAction: self.onDecision?(id, true)
                case Self.rejectAction: self.onDecision?(id, false)
                default: self.onOpenAlert?()
                }
            }
        }
    }
}
