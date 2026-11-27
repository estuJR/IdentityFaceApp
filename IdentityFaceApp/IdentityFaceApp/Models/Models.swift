import Foundation

// MARK: - Mac

/// Estado general de la Mac que protege la app.
enum MacStatus: String, Codable {
    /// En línea y protegida.
    case protected
    /// Alguien acaba de poner la contraseña: se toma la foto y se analiza.
    case scanning
    /// Bloqueada por completo (rostro no reconocido o bloqueo manual).
    case locked
}

/// Partes de la Mac que se pueden bloquear sin bloquear toda la computadora.
enum MacPart: String, Codable, CaseIterable, Identifiable {
    case apps, files, shortcuts, notifications

    var id: String { rawValue }

    var title: String {
        switch self {
        case .apps: "Aplicaciones"
        case .files: "Archivos"
        case .shortcuts: "Atajos"
        case .notifications: "Notificaciones"
        }
    }

    var subtitle: String {
        switch self {
        case .apps: "Nadie puede abrir apps"
        case .files: "Finder y carpetas ocultos"
        case .shortcuts: "Teclas y Spotlight desactivados"
        case .notifications: "Sin avisos en pantalla"
        }
    }

    var symbol: String {
        switch self {
        case .apps: "square.grid.2x2"
        case .files: "folder"
        case .shortcuts: "keyboard"
        case .notifications: "bell"
        }
    }

    /// Texto que se muestra en la pantalla de la Mac cuando está activo.
    var macBadge: String {
        switch self {
        case .apps: "Apps bloqueadas"
        case .files: "Archivos bloqueados"
        case .shortcuts: "Atajos desactivados"
        case .notifications: "Notificaciones en silencio"
        }
    }
}

// MARK: - Rostros

enum FaceRole: String, Codable {
    case owner, family
}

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

    var photoCount: Int { max(featurePrints.count, samplePhotoCount) }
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

struct Subscription: Identifiable, Codable, Hashable {
    var id = UUID()
    var name: String
    /// Día de cobro del mes (1 a 30).
    var day: Int
    var amount: Double
}
