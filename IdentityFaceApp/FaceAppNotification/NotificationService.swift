import CloudKit
import UserNotifications

/// Extensión de notificaciones: antes de mostrar la alerta de iCloud, baja el registro de la Mac,
/// lo descifra con la llave de vinculación y agrega la foto de quien está frente a la Mac.
/// Si no hay foto (por ejemplo, la alerta de prueba), muestra el logo de la app.
final class NotificationService: UNNotificationServiceExtension {
    private var contentHandler: ((UNNotificationContent) -> Void)?
    private var bestAttempt: UNMutableNotificationContent?
    private var task: Task<Void, Never>?

    override func didReceive(_ request: UNNotificationRequest,
                             withContentHandler contentHandler: @escaping (UNNotificationContent) -> Void) {
        self.contentHandler = contentHandler
        guard let content = request.content.mutableCopy() as? UNMutableNotificationContent else {
            contentHandler(request.content)
            return
        }
        bestAttempt = content
        let userInfo = request.content.userInfo
        task = Task { @MainActor in
            await Self.enrich(content, userInfo: userInfo)
            self.finish()
        }
    }

    /// iOS da unos 30 segundos; si se acaban, se muestra lo que haya (al menos con el logo).
    override func serviceExtensionTimeWillExpire() {
        task?.cancel()
        if let bestAttempt, bestAttempt.attachments.isEmpty, let logo = Self.logoAttachment() {
            bestAttempt.attachments = [logo]
        }
        finish()
    }

    private func finish() {
        guard let contentHandler, let bestAttempt else { return }
        self.contentHandler = nil
        contentHandler(bestAttempt)
    }

    // MARK: - Contenido

    @MainActor
    private static func enrich(_ content: UNMutableNotificationContent, userInfo: [AnyHashable: Any]) async {
        if let message = await fetchMessage(userInfo: userInfo), case .login(let report) = message {
            if report.lockedMac {
                content.title = "Alguien entró a tu Mac"
                content.body = "El rostro no coincide con Dueño ni Familia. La Mac quedó bloqueada. Toca para decidir."
                content.interruptionLevel = .timeSensitive
            } else if let name = report.personName {
                content.title = "\(name) entró a tu Mac"
                content.body = "Rostro reconocido."
            } else if let note = report.note {
                content.title = "FaceApp"
                content.body = note
            }
            if let jpeg = report.photoJPEG, let photo = attachment(jpeg: jpeg, id: report.id) {
                content.attachments = [photo]
                return
            }
        }
        if let logo = logoAttachment() { content.attachments = [logo] }
    }

    @MainActor
    private static func fetchMessage(userInfo: [AnyHashable: Any]) async -> LinkMessage? {
        guard let push = CKNotification(fromRemoteNotificationDictionary: userInfo) as? CKQueryNotification,
              let recordName = push.recordID?.recordName,
              let pairing = Keychain.loadCodable(PairingInfo.self, account: PairingInfo.keychainAccount)
        else { return nil }
        let channel = CloudChannel(pairing: pairing, inboxType: CloudRelay.intruderType, maxAge: 86_400)
        return try? await channel.fetchMessage(recordName: recordName)
    }

    /// Las imágenes de una notificación deben ser un archivo; iOS lo mueve a su propio almacén.
    private static func attachment(jpeg: Data, id: UUID) -> UNNotificationAttachment? {
        let url = FileManager.default.temporaryDirectory.appending(path: "intruso-\(id.uuidString).jpg")
        do {
            try jpeg.write(to: url)
            return try UNNotificationAttachment(identifier: "foto", url: url, options: nil)
        } catch {
            return nil
        }
    }

    private static func logoAttachment() -> UNNotificationAttachment? {
        guard let source = Bundle.main.url(forResource: "logo", withExtension: "png") else { return nil }
        // Se copia porque iOS se queda con el archivo adjunto.
        let url = FileManager.default.temporaryDirectory.appending(path: "logo-\(UUID().uuidString).png")
        do {
            try FileManager.default.copyItem(at: source, to: url)
            return try UNNotificationAttachment(identifier: "logo", url: url, options: nil)
        } catch {
            return nil
        }
    }
}
