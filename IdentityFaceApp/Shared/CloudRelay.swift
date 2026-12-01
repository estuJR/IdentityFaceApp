import CloudKit
import CryptoKit
import Foundation

/// Relevo por iCloud (CloudKit, base de datos privada de tu cuenta) para cuando
/// el iPhone y la Mac NO están en la misma red Wi-Fi.
///
/// - La Mac guarda un registro "Intruder" → iCloud manda una notificación push al iPhone.
/// - El iPhone guarda registros "Command" (Aceptar/Rechazar, bloquear, mensajes) → la Mac los lee cada pocos segundos.
///
/// El contenido va cifrado con la llave de vinculación (ChaCha20-Poly1305):
/// ni siquiera en iCloud se puede leer la foto ni las órdenes.
/// Requisito: el iPhone y la Mac deben usar la misma cuenta de iCloud.
enum CloudRelay {
    static let containerID = "iCloud.com.javieralvizures.identityface"
    static let zoneID = CKRecordZone.ID(zoneName: "FaceApp", ownerName: CKCurrentUserDefaultName)
    /// Mac → iPhone. Al crearse, llega la notificación push.
    static let intruderType = "Intruder"
    /// iPhone → Mac.
    static let commandType = "Command"
    static let subscriptionID = "faceapp-intruder-alerts"
}

private struct CloudEnvelope: Codable {
    var macID: String
    var sentAt: Date
    var message: LinkMessage
}

final class CloudChannel {
    let pairing: PairingInfo
    /// Tipo de registro que lee este lado (la Mac lee "Command", el iPhone lee "Intruder").
    let inboxType: String
    /// Cuánto tiempo sigue siendo válido un mensaje (las órdenes viejas no se aplican).
    let maxAge: TimeInterval

    private(set) var lastProblem: String?
    private var zoneReady = false
    private var fetching = false

    private var container: CKContainer { CKContainer(identifier: CloudRelay.containerID) }
    private var database: CKDatabase { container.privateCloudDatabase }
    private var key: SymmetricKey { SymmetricKey(data: pairing.key) }
    private var tokenKey: String { "cloud-token-\(inboxType)-\(pairing.macID)" }
    private var sentKey: String { "cloud-sent-\(pairing.macID)" }

    init(pairing: PairingInfo, inboxType: String, maxAge: TimeInterval) {
        self.pairing = pairing
        self.inboxType = inboxType
        self.maxAge = maxAge
    }

    /// `true` si hay una cuenta de iCloud activa en este equipo.
    func isAvailable() async -> Bool {
        do {
            let status = try await container.accountStatus()
            lastProblem = status == .available ? nil : "Inicia sesión en iCloud para recibir alertas fuera de casa."
            return status == .available
        } catch {
            lastProblem = error.localizedDescription
            return false
        }
    }

    func prepare() async throws {
        guard !zoneReady else { return }
        _ = try await database.modifyRecordZones(saving: [CKRecordZone(zoneID: CloudRelay.zoneID)], deleting: [])
        zoneReady = true
    }

    /// Guarda un mensaje cifrado en iCloud.
    func send(_ message: LinkMessage, as recordType: String, id: UUID = UUID()) async throws {
        try await prepare()
        let envelope = CloudEnvelope(macID: pairing.macID, sentAt: .now, message: message)
        let sealed = try ChaChaPoly.seal(JSONEncoder().encode(envelope), using: key).combined
        let record = CKRecord(recordType: recordType, recordID: CKRecord.ID(recordName: id.uuidString, zoneID: CloudRelay.zoneID))
        record["payload"] = sealed as NSData
        record["sentAt"] = Date() as NSDate
        _ = try await database.modifyRecords(saving: [record], deleting: [], savePolicy: .allKeys)
        rememberSent(record.recordID.recordName)
        await cleanupOldSent()
    }

    /// Lee y descifra un solo mensaje (lo usa la extensión de notificaciones para mostrar la foto).
    func fetchMessage(recordName: String) async throws -> LinkMessage? {
        let id = CKRecord.ID(recordName: recordName, zoneID: CloudRelay.zoneID)
        let record = try await database.record(for: id)
        guard let data = record["payload"] as? Data,
              let envelope = open(data),
              envelope.macID == pairing.macID,
              Date().timeIntervalSince(envelope.sentAt) < maxAge
        else { return nil }
        return envelope.message
    }

    /// Mensajes nuevos desde la última vez (descifrados y de esta Mac).
    func fetchNew() async throws -> [(id: UUID, message: LinkMessage)] {
        guard !fetching else { return [] }
        fetching = true
        defer { fetching = false }
        try await prepare()

        var results: [(UUID, LinkMessage)] = []
        var token = loadToken()
        var more = true
        while more {
            let changes: (modificationResultsByID: [CKRecord.ID: Result<CKDatabase.RecordZoneChange.Modification, Error>],
                          deletions: [CKDatabase.RecordZoneChange.Deletion],
                          changeToken: CKServerChangeToken, moreComing: Bool)
            do {
                changes = try await database.recordZoneChanges(inZoneWith: CloudRelay.zoneID, since: token)
            } catch let error as CKError where error.code == .changeTokenExpired {
                token = nil
                continue
            }
            for (recordID, result) in changes.modificationResultsByID {
                guard case .success(let modification) = result else { continue }
                let record = modification.record
                guard record.recordType == inboxType,
                      let data = record["payload"] as? Data,
                      let envelope = open(data),
                      envelope.macID == pairing.macID,
                      Date().timeIntervalSince(envelope.sentAt) < maxAge
                else { continue }
                results.append((UUID(uuidString: recordID.recordName) ?? UUID(), envelope.message))
            }
            token = changes.changeToken
            more = changes.moreComing
        }
        saveToken(token)
        return results.sorted { $0.0.uuidString < $1.0.uuidString }
    }

    /// iPhone: pide a iCloud la notificación push cada vez que la Mac guarde un "Intruder".
    func ensureIntruderSubscription(alertBody: String, category: String) async throws {
        try await prepare()
        let subscription = CKQuerySubscription(recordType: CloudRelay.intruderType, predicate: NSPredicate(value: true),
                                               subscriptionID: CloudRelay.subscriptionID, options: [.firesOnRecordCreation])
        subscription.zoneID = CloudRelay.zoneID
        let info = CKSubscription.NotificationInfo()
        info.title = "Identity FaceApp"
        info.alertBody = alertBody
        info.soundName = "default"
        info.category = category
        info.shouldSendContentAvailable = true
        // Deja que la extensión de notificaciones agregue la foto antes de mostrarla.
        info.shouldSendMutableContent = true
        subscription.notificationInfo = info
        do {
            _ = try await database.modifySubscriptions(saving: [subscription], deleting: [])
        } catch let error as CKError where ![.networkUnavailable, .networkFailure, .notAuthenticated, .quotaExceeded].contains(error.code) {
            // El tipo de registro todavía no existe en iCloud: se crea uno vacío y se reintenta.
            let dummy = CKRecord(recordType: CloudRelay.intruderType, recordID: CKRecord.ID(recordName: "setup-\(UUID().uuidString)", zoneID: CloudRelay.zoneID))
            dummy["payload"] = Data() as NSData
            dummy["sentAt"] = Date.distantPast as NSDate
            _ = try await database.modifyRecords(saving: [dummy], deleting: [])
            _ = try await database.modifyRecords(saving: [], deleting: [dummy.recordID])
            _ = try await database.modifySubscriptions(saving: [subscription], deleting: [])
        }
    }

    // MARK: - Privado

    private func open(_ data: Data) -> CloudEnvelope? {
        guard let box = try? ChaChaPoly.SealedBox(combined: data),
              let plain = try? ChaChaPoly.open(box, using: key)
        else { return nil }
        return try? JSONDecoder().decode(CloudEnvelope.self, from: plain)
    }

    private func loadToken() -> CKServerChangeToken? {
        guard let raw = UserDefaults.standard.data(forKey: tokenKey) else { return nil }
        return try? NSKeyedUnarchiver.unarchivedObject(ofClass: CKServerChangeToken.self, from: raw)
    }

    private func saveToken(_ token: CKServerChangeToken?) {
        guard let token, let raw = try? NSKeyedArchiver.archivedData(withRootObject: token, requiringSecureCoding: true) else { return }
        UserDefaults.standard.set(raw, forKey: tokenKey)
    }

    /// Cada lado borra lo que él mismo mandó después de un día, para no llenar iCloud.
    private func rememberSent(_ name: String) {
        var sent = UserDefaults.standard.dictionary(forKey: sentKey) as? [String: Double] ?? [:]
        sent[name] = Date().timeIntervalSince1970
        UserDefaults.standard.set(sent, forKey: sentKey)
    }

    private func cleanupOldSent() async {
        var sent = UserDefaults.standard.dictionary(forKey: sentKey) as? [String: Double] ?? [:]
        let limit = Date().addingTimeInterval(-86_400).timeIntervalSince1970
        let old = sent.filter { $0.value < limit }.map(\.key)
        guard !old.isEmpty else { return }
        let ids = old.map { CKRecord.ID(recordName: $0, zoneID: CloudRelay.zoneID) }
        _ = try? await database.modifyRecords(saving: [], deleting: ids)
        old.forEach { sent[$0] = nil }
        UserDefaults.standard.set(sent, forKey: sentKey)
    }
}

extension CKQueryNotification {
    /// Id del evento (el nombre del registro es el UUID del intruso).
    var faceAppEventID: UUID? { recordID.flatMap { UUID(uuidString: $0.recordName) } }
}

extension PairingInfo {
    /// Cuenta del Llavero donde el iPhone guarda la vinculación (la lee también la extensión de notificaciones).
    static let keychainAccount = "mac-pairing"
}
