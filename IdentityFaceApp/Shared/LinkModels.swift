import Foundation

// Código compartido entre la app del iPhone y la app de la Mac.

// MARK: - Estado de la Mac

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

/// Lo que la Mac necesita saber de cada persona para reconocerla.
struct FaceProfile: Codable, Identifiable, Hashable {
    var id: UUID
    var name: String
    var role: FaceRole
    var canEnter: Bool
    /// Huellas de Vision (VNFeaturePrintObservation archivadas).
    var featurePrints: [Data]
    /// Con qué versión del análisis se hicieron las huellas (nil = versión 1).
    /// Huellas de versiones distintas no se pueden comparar entre sí.
    var printVersion: Int? = nil

    /// Tiene huellas de la versión actual.
    var hasCurrentPrints: Bool { !featurePrints.isEmpty && (printVersion ?? 1) == FaceCore.printVersion }
}

/// Rostros que mandó un iPhone en particular.
struct FaceSource: Codable, Hashable, Identifiable {
    var id: String { deviceID }
    var deviceID: String
    var deviceName: String
    var profiles: [FaceProfile]
    var updatedAt: Date
}

// MARK: - Reportes de la Mac

struct StatusReport: Codable, Hashable {
    var macName: String
    var status: MacStatus
    var lockedParts: [MacPart]
    var pendingEventID: UUID?
    var facesWithPhotos: Int
    var cameraAllowed: Bool
    /// Permiso de Accesibilidad (necesario para bloquear atajos).
    var accessibilityAllowed: Bool
}

/// Alguien inició sesión en la Mac y se analizó su rostro.
struct LoginReport: Codable, Hashable, Identifiable {
    var id: UUID
    var date: Date
    var personID: UUID?
    var personName: String?
    var role: FaceRole?
    var distance: Double?
    var photoJPEG: Data?
    /// Por qué no se pudo reconocer (sin rostro, cámara sin permiso…).
    var note: String?
    /// `true` si la Mac quedó bloqueada y espera la decisión del dueño.
    var lockedMac: Bool = false

    var isKnown: Bool { personID != nil }
}

struct AppMinutes: Codable, Hashable {
    var name: String
    var minutes: Int
}

struct ActivityReport: Codable, Hashable {
    var activeApp: String
    var activeWindow: String
    var usage: [AppMinutes]
    var updatedAt: Date
}

// MARK: - Mensajes entre iPhone y Mac

enum LinkMessage: Codable {
    // iPhone → Mac
    case hello(deviceName: String)
    /// Los rostros que registró ESE iPhone. La Mac los guarda aparte por `deviceID`,
    /// así un segundo iPhone vinculado no borra los del primero.
    case syncFaces(profiles: [FaceProfile], threshold: Double, deviceID: String, deviceName: String)
    case setLocked(part: MacPart, locked: Bool)
    case lockAll
    case unlock
    case showMessage(text: String)
    case takePhoto(requestID: UUID)
    case requestActivity
    case decision(eventID: UUID, accept: Bool)

    // Mac → iPhone
    case status(StatusReport)
    case login(LoginReport)
    case photo(requestID: UUID, jpeg: Data?, personName: String?, error: String?)
    case activity(ActivityReport)
}

// MARK: - Vinculación

/// Datos para vincular el iPhone con una Mac. Se comparten con un código QR.
struct PairingInfo: Codable, Equatable {
    /// Identificador corto de la Mac (es su nombre en la red Bonjour).
    var macID: String
    var macName: String
    /// Llave secreta de 32 bytes con la que se cifra todo.
    var key: Data

    static let scheme = "identityface"

    var link: String {
        var c = URLComponents()
        c.scheme = Self.scheme
        c.host = "pair"
        c.queryItems = [
            URLQueryItem(name: "id", value: macID),
            URLQueryItem(name: "k", value: key.base64URLEncoded),
            URLQueryItem(name: "n", value: macName),
        ]
        return c.string ?? ""
    }

    init(macID: String, macName: String, key: Data) {
        self.macID = macID
        self.macName = macName
        self.key = key
    }

    init?(link: String) {
        guard let c = URLComponents(string: link.trimmingCharacters(in: .whitespacesAndNewlines)),
              c.scheme == Self.scheme, c.host == "pair",
              let id = c.queryItems?.first(where: { $0.name == "id" })?.value, !id.isEmpty,
              let k = c.queryItems?.first(where: { $0.name == "k" })?.value,
              let key = Data(base64URLEncoded: k), key.count == 32
        else { return nil }
        self.macID = id
        self.macName = c.queryItems?.first(where: { $0.name == "n" })?.value ?? "Mac"
        self.key = key
    }
}

extension Data {
    var base64URLEncoded: String {
        base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    init?(base64URLEncoded text: String) {
        var s = text.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        while s.count % 4 != 0 { s += "=" }
        self.init(base64Encoded: s)
    }
}
