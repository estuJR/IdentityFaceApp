import AppIntents
import Foundation

/// Acción para la app Atajos: registra un pago con tarjeta y lo resta de la cuenta monetaria.
///
/// Se usa con la automatización **Atajos → Automatización → Transacción** (cuando pagas con Apple Pay):
/// Atajos le pasa el monto, el comercio y el nombre de la tarjeta.
struct RegisterCardPaymentIntent: AppIntent {
    static let title: LocalizedStringResource = "Registrar pago con tarjeta"
    static let description = IntentDescription(
        "Resta un pago de tu cuenta monetaria en FaceApp. Úsalo en una automatización de Atajos de tipo Transacción para que cada pago con Apple Pay se registre solo.",
        categoryName: "Bank"
    )
    static let openAppWhenRun = false

    @Parameter(title: "Monto", description: "El monto del pago (en la automatización: Monto / Amount).")
    var amount: String

    @Parameter(title: "Comercio", description: "Dónde pagaste (en la automatización: Comercio / Merchant).")
    var merchant: String?

    @Parameter(title: "Tarjeta", description: "Con qué tarjeta pagaste (en la automatización: Nombre / Name).")
    var card: String?

    static var parameterSummary: some ParameterSummary {
        Summary("Registrar pago de \(\.$amount) en \(\.$merchant)") {
            \.$card
        }
    }

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        guard let value = Money.amount(in: amount) ?? Money.parse(amount) else {
            throw PaymentIntentError.noAmount(amount)
        }
        let store = AppStore.shared
        let movement = store.recordCardPayment(amount: value, merchant: merchant, card: card, source: "Apple Pay")
        return .result(dialog: "\(Money.format(value)) en \(movement.name) (\(movement.category.rawValue)). Te quedan \(Money.format(store.data.checking)) en la monetaria.")
    }
}

/// Acción para la app Atajos: lee el SMS del banco y registra el pago.
///
/// Se usa con la automatización **Atajos → Automatización → Mensaje** (cuando llega un mensaje del banco):
/// sirve también para pagos con la tarjeta física o en línea.
struct RegisterBankMessageIntent: AppIntent {
    static let title: LocalizedStringResource = "Registrar pago desde mensaje del banco"
    static let description = IntentDescription(
        "Busca el monto en el mensaje de tu banco (por ejemplo \"Compra por Q125.50 en SUPER LA TORRE\") y lo resta de tu cuenta monetaria.",
        categoryName: "Bank"
    )
    static let openAppWhenRun = false

    @Parameter(title: "Mensaje", description: "El texto del SMS del banco (en la automatización: Contenido / Content).")
    var message: String

    static var parameterSummary: some ParameterSummary {
        Summary("Registrar pago desde \(\.$message)")
    }

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        guard let value = Money.amount(in: message) else {
            throw PaymentIntentError.noAmount(message)
        }
        let store = AppStore.shared
        let movement = store.recordCardPayment(amount: value, merchant: Self.merchant(in: message), card: nil, source: "Mensaje del banco")
        return .result(dialog: "\(Money.format(value)) en \(movement.name) registrado. Te quedan \(Money.format(store.data.checking)) en la monetaria.")
    }

    /// Intenta sacar el comercio: lo que viene después de " en " o " EN " hasta el siguiente punto o coma.
    static func merchant(in text: String) -> String? {
        guard let regex = try? NSRegularExpression(pattern: #"(?i)\b(?:en|comercio:?)\s+([A-ZÁÉÍÓÚÑ0-9][^.,;\n]{2,40})"#),
              let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              let range = Range(match.range(at: 1), in: text)
        else { return nil }
        var name = String(text[range])
        // Corta lo que ya no es el comercio: "UBER TRIP el 30/11" → "UBER TRIP".
        if let stop = name.range(of: #"(?i)\s+(el|a las|con|tarjeta|fecha|del)\b"#, options: .regularExpression) {
            name = String(name[..<stop.lowerBound])
        }
        name = name.trimmingCharacters(in: .whitespaces)
        // Evita quedarse con frases como "en su cuenta".
        if name.lowercased().hasPrefix("su ") || name.lowercased().hasPrefix("tu ") { return nil }
        return name.capitalized
    }
}

enum PaymentIntentError: LocalizedError {
    case noAmount(String)

    var errorDescription: String? {
        switch self {
        case .noAmount(let text): "No encontré el monto en \"\(text.prefix(60))\"."
        }
    }
}

/// Frases para Siri y la galería de Atajos.
struct FaceAppShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: RegisterCardPaymentIntent(),
            phrases: ["Registrar pago en \(.applicationName)", "Anotar gasto en \(.applicationName)"],
            shortTitle: "Registrar pago",
            systemImageName: "creditcard"
        )
        AppShortcut(
            intent: RegisterBankMessageIntent(),
            phrases: ["Registrar mensaje del banco en \(.applicationName)"],
            shortTitle: "Pago desde SMS",
            systemImageName: "message"
        )
    }
}
