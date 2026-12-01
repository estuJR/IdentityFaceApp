import Foundation

// MARK: - Rostros

/// Una persona que puede entrar a la Mac (el dueño o alguien de la familia).
struct Person: Identifiable, Codable, Hashable {
    var id = UUID()
    var name: String
    var relation: String
    var role: FaceRole
    var palette: Palette
    /// Miniatura JPEG del rostro (opcional).
    var thumbnail: Data?
    /// Huellas faciales (Vision feature prints archivados) de cada foto registrada.
    var featurePrints: [Data] = []
    /// Fotos registradas cuando se creó con datos de ejemplo.
    var samplePhotoCount: Int = 0
    var canEnter: Bool = true
    /// Versión del análisis con que se escaneó (nil = versión 1, antes de la mejora).
    var printVersion: Int?

    var photoCount: Int { max(featurePrints.count, samplePhotoCount) }
    /// Tiene rostro escaneado con la versión actual del análisis.
    var hasCurrentFace: Bool { !featurePrints.isEmpty && (printVersion ?? 1) == FaceCore.printVersion }
    /// Tiene rostro, pero de la versión vieja: hay que volver a escanear.
    var needsRescan: Bool { !featurePrints.isEmpty && !hasCurrentFace }
}

// MARK: - Entradas a la Mac

enum EntryKind: String, Codable {
    case recognized   // el dueño
    case family       // alguien de la familia
    case accepted     // desconocido aceptado desde el iPhone
    case rejected     // desconocido rechazado desde el iPhone
    case pending      // desconocido esperando decisión

    var label: String {
        switch self {
        case .recognized: "Reconocido"
        case .family: "Familia"
        case .accepted: "Aceptado"
        case .rejected: "Rechazado"
        case .pending: "Pendiente"
        }
    }

    var isBad: Bool { self == .rejected || self == .pending }
}

struct LoginEntry: Identifiable, Codable, Hashable {
    var id = UUID()
    var date: Date
    var title: String
    var kind: EntryKind
    var photoID: UUID?
}

/// Quién aparece en una foto tomada por la Mac.
enum PhotoSubject: String, Codable {
    case owner, family, unknown
}

struct CapturedPhoto: Identifiable, Codable, Hashable {
    var id = UUID()
    var date: Date
    var subject: PhotoSubject
    var personName: String?
    /// Imagen real si la Mac la envió; si es nil se dibuja una silueta.
    var imageData: Data?
    /// Las fotos aceptadas se mandan a la papelera.
    var inTrash: Bool = false
}

/// Mensaje enviado a la pantalla de la Mac.
struct MacMessage: Identifiable, Codable, Hashable {
    var id = UUID()
    var date: Date
    var text: String
}

// MARK: - Actividad

struct AppUsage: Identifiable, Codable, Hashable {
    var id: String { name }
    var name: String
    var minutes: Int
    var palette: Palette
}

struct MacActivity: Codable, Hashable {
    var activeApp: String
    var activeWindow: String
    var usage: [AppUsage]
    var updatedAt: Date

    var totalMinutes: Int { usage.reduce(0) { $0 + $1.minutes } }
}

/// Uso de un día (para la pestaña Days).
struct DayUsage: Codable, Hashable {
    var hours: Double
    var firstLogin: Date?
    var sleep: Date?
    var topApps: [AppUsage]
}

// MARK: - Bank

enum Category: String, Codable, CaseIterable, Identifiable {
    case comida = "Comida"
    case compras = "Compras"
    case transporte = "Transporte"
    case entretenimiento = "Entretenimiento"
    case suscripciones = "Suscripciones"
    case ingreso = "Ingreso"

    var id: String { rawValue }

    var palette: Palette {
        switch self {
        case .comida: .orange
        case .compras: .cyan
        case .transporte: .green
        case .entretenimiento: .pink
        case .suscripciones: .blue
        case .ingreso: .green
        }
    }

    static var expenses: [Category] { allCases.filter { $0 != .ingreso } }
}

enum Account: String, Codable, CaseIterable, Identifiable {
    case ahorros = "Ahorros"
    case monetaria = "Monetaria"
    var id: String { rawValue }
}

struct Movement: Identifiable, Codable, Hashable {
    var id = UUID()
    var name: String
    var category: Category
    var date: Date
    var detail: String
    /// Negativo = gasto, positivo = ingreso.
    var amount: Double
    var account: Account = .monetaria
    /// Pase de ahorros a monetaria (no cuenta como ingreso ni gasto).
    var isTransfer: Bool = false
}

/// Moneda en la que te cobran algo.
enum Currency: String, Codable, CaseIterable, Identifiable {
    case usd, gtq
    var id: String { rawValue }

    var label: String {
        switch self {
        case .usd: "Dólares ($)"
        case .gtq: "Quetzales (Q)"
        }
    }
}

struct Subscription: Identifiable, Codable, Hashable {
    var id = UUID()
    var name: String
    /// Día de cobro del mes (1 a 30).
    var day: Int
    /// Monto en la moneda de `currency`.
    var amount: Double
    var currency: Currency = .gtq

    init(id: UUID = UUID(), name: String, day: Int, amount: Double, currency: Currency = .gtq) {
        self.id = id
        self.name = name
        self.day = day
        self.amount = amount
        self.currency = currency
    }

    /// Las suscripciones guardadas antes no tenían moneda: eran en quetzales.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        name = try c.decode(String.self, forKey: .name)
        day = try c.decode(Int.self, forKey: .day)
        amount = try c.decode(Double.self, forKey: .amount)
        currency = (try? c.decodeIfPresent(Currency.self, forKey: .currency)) ?? .gtq
    }

    /// Cuánto es en quetzales con el tipo de cambio dado.
    func inQuetzales(rate: Double) -> Double {
        currency == .usd ? amount * rate : amount
    }

    /// "$15.99" o "Q 39.00".
    var formatted: String { Money.format(amount, in: currency) }
}
