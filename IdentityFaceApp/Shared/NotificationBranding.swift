#if os(iOS)
import Intents
import UserNotifications

/// Notificación "de comunicación" (como las de mensajes): a la izquierda se ve el logo de FaceApp
/// en grande, en lugar del ícono pequeño que iOS guarda en caché.
/// La usan la app (alertas por Wi-Fi) y la extensión de notificaciones (alertas por iCloud).
enum NotificationBranding {
    nonisolated static func branded(_ content: UNNotificationContent) async -> UNNotificationContent {
        guard let url = Bundle.main.url(forResource: "notification-logo", withExtension: "png"),
              let logo = try? Data(contentsOf: url)
        else { return content }

        let sender = INPerson(personHandle: INPersonHandle(value: "faceapp-mac", type: .unknown),
                              nameComponents: nil,
                              displayName: content.title.isEmpty ? "FaceApp" : content.title,
                              image: INImage(imageData: logo),
                              contactIdentifier: nil,
                              customIdentifier: "faceapp-mac")
        let intent = INSendMessageIntent(recipients: nil,
                                         outgoingMessageType: .outgoingMessageText,
                                         content: content.body,
                                         speakableGroupName: nil,
                                         conversationIdentifier: "faceapp-alertas",
                                         serviceName: nil,
                                         sender: sender,
                                         attachments: nil)
        intent.setImage(INImage(imageData: logo), forParameterNamed: \.sender)
        let interaction = INInteraction(intent: intent, response: nil)
        interaction.direction = .incoming
        try? await interaction.donate()
        return (try? content.updating(from: intent)) ?? content
    }
}
#endif
