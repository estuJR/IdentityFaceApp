import Foundation
import Network
import UIKit
import UserNotifications

enum MacLinkError: LocalizedError {
    case offline, timeout, failed(String)

    var errorDescription: String? {
        switch self {
        case .offline: "La Mac no está conectada."
        case .timeout: "La Mac no respondió."
        case .failed(let text): text
        }
    }
}

/// Lo que el iPhone le puede pedir a la Mac.
/// `NetworkMacConnection` habla con la app de la Mac; `SimulatedMacConnection` es para probar sin Mac.
protocol MacConnection: AnyObject {
    var macName: String { get }
    var isOnline: Bool { get }
    var isSimulated: Bool { get }
    /// Texto corto del estado de la conexión ("Conectada", "Buscando tu Mac…").
    var connectionText: String { get }

    /// Mensajes que llegan de la Mac (estado, inicios de sesión…).
    var onEvent: ((LinkMessage) -> Void)? { get set }
    /// Mensajes que llegan por iCloud (cuando no hay red local). La notificación push ya la mostró iOS.
    var onCloudEvent: ((LinkMessage) -> Void)? { get set }
    /// Hay iCloud para mandar y recibir aunque no estés en la misma red.
    var cloudReady: Bool { get }
    /// Revisa iCloud por alertas nuevas de la Mac.
    func refreshCloud() async
    /// Estado de las alertas fuera de casa (para mostrarlo en pantalla).
    var cloudDiagnosis: String { get }
    /// `true` cuando iCloud ya quedó listo para mandar notificaciones push.
    var alertsReady: Bool { get }
    /// Se conectó o se desconectó.
    var onStateChange: (() -> Void)? { get set }

    func start()
    func stop()
    func setLocked(_ part: MacPart, locked: Bool) async throws
    func lockEntireMac() async throws
    func unlock() async throws
    func show(message: String) async throws
    func takePhoto() async throws -> CapturedPhoto
    func fetchActivity() async throws -> MacActivity
    func decide(eventID: UUID, accept: Bool) async throws
    func syncFaces(_ profiles: [FaceProfile], threshold: Double)
}

// MARK: - Mac real (red Wi-Fi)

/// Busca la Mac vinculada en la red (Bonjour) y se conecta con el canal cifrado.
final class NetworkMacConnection: MacConnection {
    let pairing: PairingInfo
    private(set) var macName: String
    private(set) var isOnline = false
    private(set) var connectionText = "Buscando tu Mac…"
    let isSimulated = false

    var onEvent: ((LinkMessage) -> Void)?
    var onCloudEvent: ((LinkMessage) -> Void)?
    var onStateChange: (() -> Void)?
    private(set) var cloudReady = false
    private(set) var alertsReady = false
    private(set) var cloudDiagnosis = "Revisando iCloud…"

    private let cloud: CloudChannel
    private var cloudTask: Task<Void, Never>?
    private var browser: NWBrowser?
    private var channel: LinkChannel?
    private var running = false
    private var retryTask: Task<Void, Never>?
    private var photoWaiters: [UUID: CheckedContinuation<CapturedPhoto, Error>] = [:]
    private var activityWaiters: [CheckedContinuation<MacActivity, Error>] = []
    private var lifecycle: [NSObjectProtocol] = []

    init(pairing: PairingInfo) {
        self.pairing = pairing
        self.macName = pairing.macName
        self.cloud = CloudChannel(pairing: pairing, inboxType: CloudRelay.intruderType, maxAge: 86_400)
    }

    /// Prepara iCloud: pide las notificaciones push de intrusos (reintenta hasta lograrlo)
    /// y revisa cada 15 s si no hay red local.
    private func startCloud() {
        cloudTask?.cancel()
        cloudTask = Task { [weak self] in
            while let self, !Task.isCancelled {
                await self.checkCloudSetup()
                await self.refreshCloud()
                try? await Task.sleep(for: .seconds(self.alertsReady ? (self.isOnline ? 60 : 15) : 10))
            }
        }
    }

    /// Verifica iCloud, la suscripción de alertas y el permiso de notificaciones.
    func checkCloudSetup() async {
        guard await cloud.isAvailable() else {
            cloudReady = false
            alertsReady = false
            cloudDiagnosis = cloud.lastProblem ?? "iCloud no disponible en este iPhone."
            onStateChange?()
            return
        }
        cloudReady = true
        if !alertsReady {
            do {
                try await cloud.ensureIntruderSubscription(
                    alertBody: "Tu Mac detectó a alguien. Toca para ver la foto y decidir.",
                    category: NotificationService.intruderCategory)
                alertsReady = true
            } catch {
                cloudDiagnosis = "iCloud no aceptó la suscripción de alertas: \(error.localizedDescription)"
                onStateChange?()
                return
            }
        }
        let settings = await UNUserNotificationCenter.current().notificationSettings()
        switch settings.authorizationStatus {
        case .authorized, .provisional, .ephemeral:
            cloudDiagnosis = "Alertas fuera de casa activas"
        case .denied:
            cloudDiagnosis = "Las notificaciones de FaceApp están apagadas. Actívalas en Ajustes → Notificaciones → FaceApp."
        default:
            cloudDiagnosis = "Falta permitir las notificaciones de FaceApp."
        }
        onStateChange?()
    }

    func refreshCloud() async {
        do {
            let items = try await cloud.fetchNew()
            for item in items { onCloudEvent?(item.message) }
        } catch {
            cloudDiagnosis = "No se pudo leer iCloud: \(error.localizedDescription)"
            onStateChange?()
        }
    }

    /// Órdenes que pueden viajar por iCloud cuando no hay red local.
    private func sendAnywhere(_ message: LinkMessage) throws {
        if let channel, isOnline {
            channel.send(message)
        } else if cloudReady {
            Task { [cloud] in try? await cloud.send(message, as: CloudRelay.commandType) }
        } else {
            throw MacLinkError.offline
        }
    }

    func start() {
        guard !running else { return }
        running = true
        browse()
        startCloud()
        // Al volver a abrir la app se reconecta (iOS corta las conexiones en segundo plano).
        lifecycle.append(NotificationCenter.default.addObserver(forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.running else { return }
                Task { await self.refreshCloud() }
                if self.channel == nil { self.browse() }
            }
        })
    }

    func stop() {
        running = false
        retryTask?.cancel()
        cloudTask?.cancel()
        browser?.cancel()
        browser = nil
        channel?.close()
        channel = nil
        lifecycle.forEach { NotificationCenter.default.removeObserver($0) }
        lifecycle = []
        setOnline(false, text: "Desconectada")
    }

    private func browse() {
        browser?.cancel()
        let browser = NWBrowser(for: .bonjour(type: LinkNetwork.serviceType, domain: nil), using: LinkNetwork.parameters())
        browser.browseResultsChangedHandler = { [weak self] results, _ in
            MainActor.assumeIsolated {
                guard let self, self.channel == nil else { return }
                for result in results {
                    if case let .service(name, _, _, _) = result.endpoint, name == self.pairing.macID {
                        self.connect(to: result.endpoint)
                        return
                    }
                }
            }
        }
        browser.stateUpdateHandler = { [weak self] state in
            MainActor.assumeIsolated {
                if case .failed(let error) = state {
                    self?.setOnline(false, text: "Red: \(error.localizedDescription)")
                    self?.scheduleRetry()
                }
                if case .waiting = state {
                    self?.setOnline(false, text: "Permite \"Red local\" para FaceApp en Ajustes del iPhone.")
                }
            }
        }
        browser.start(queue: .main)
        self.browser = browser
        setOnline(false, text: "Buscando tu Mac en la red Wi-Fi…")
    }

    private func connect(to endpoint: NWEndpoint) {
        let channel = LinkChannel(connection: NWConnection(to: endpoint, using: LinkNetwork.parameters()), key: pairing.key)
        self.channel = channel
        setOnline(false, text: "Conectando…")
        channel.onReady = { [weak self, weak channel] in
            guard let self, let channel else { return }
            self.browser?.cancel()
            self.browser = nil
            channel.send(.hello(deviceName: UIDevice.current.name))
            self.setOnline(true, text: "Conectada")
        }
        channel.onMessage = { [weak self] message in self?.route(message) }
        channel.onClose = { [weak self] reason in
            guard let self else { return }
            self.channel = nil
            self.failWaiters()
            self.setOnline(false, text: reason ?? "Desconectada")
            self.scheduleRetry()
        }
        channel.start()
    }

    private func scheduleRetry() {
        guard running else { return }
        retryTask?.cancel()
        retryTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(3))
            guard let self, !Task.isCancelled, self.running, self.channel == nil else { return }
            self.browse()
        }
    }

    private func setOnline(_ online: Bool, text: String) {
        isOnline = online
        connectionText = !online && cloudReady && !text.hasPrefix("Conectando") ? "Fuera de casa · alertas por iCloud" : text
        onStateChange?()
    }

    private func route(_ message: LinkMessage) {
        switch message {
        case .photo(let id, let jpeg, let name, let error):
            guard let waiter = photoWaiters.removeValue(forKey: id) else { return }
            if let jpeg {
                waiter.resume(returning: CapturedPhoto(date: .now, subject: name == nil ? .unknown : .owner, personName: name, imageData: jpeg))
            } else {
                waiter.resume(throwing: MacLinkError.failed(error ?? "No se pudo tomar la foto."))
            }
        case .activity(let report):
            let activity = MacActivity(report)
            let waiters = activityWaiters
            activityWaiters = []
            waiters.forEach { $0.resume(returning: activity) }
            onEvent?(message)
        case .status(let report):
            macName = report.macName
            onEvent?(message)
        default:
            onEvent?(message)
        }
    }

    private func failWaiters() {
        photoWaiters.values.forEach { $0.resume(throwing: MacLinkError.offline) }
        photoWaiters = [:]
        activityWaiters.forEach { $0.resume(throwing: MacLinkError.offline) }
        activityWaiters = []
    }

    private func send(_ message: LinkMessage) throws {
        guard let channel, isOnline else { throw MacLinkError.offline }
        channel.send(message)
    }

    // MARK: - MacConnection

    func setLocked(_ part: MacPart, locked: Bool) async throws { try sendAnywhere(.setLocked(part: part, locked: locked)) }
    func lockEntireMac() async throws { try sendAnywhere(.lockAll) }
    func unlock() async throws { try sendAnywhere(.unlock) }
    func show(message: String) async throws { try sendAnywhere(.showMessage(text: message)) }

    /// La decisión va por los dos caminos: si una se pierde, llega la otra (la Mac ignora la repetida).
    func decide(eventID: UUID, accept: Bool) async throws {
        let message = LinkMessage.decision(eventID: eventID, accept: accept)
        if let channel, isOnline { channel.send(message) }
        guard cloudReady || isOnline else { throw MacLinkError.offline }
        if cloudReady { try await cloud.send(message, as: CloudRelay.commandType) }
    }

    func syncFaces(_ profiles: [FaceProfile], threshold: Double) {
        try? send(.syncFaces(profiles: profiles, threshold: threshold,
                             deviceID: Self.deviceID, deviceName: UIDevice.current.name))
    }

    /// Identificador fijo de este iPhone (no cambia aunque se reinstale la app con el mismo equipo).
    static var deviceID: String {
        if let saved = UserDefaults.standard.string(forKey: "faceapp-device-id") { return saved }
        let id = UIDevice.current.identifierForVendor?.uuidString ?? UUID().uuidString
        UserDefaults.standard.set(id, forKey: "faceapp-device-id")
        return id
    }

    func takePhoto() async throws -> CapturedPhoto {
        let id = UUID()
        try send(.takePhoto(requestID: id))
        let timeout = Task { [weak self] in
            try? await Task.sleep(for: .seconds(15))
            guard !Task.isCancelled, let waiter = self?.photoWaiters.removeValue(forKey: id) else { return }
            waiter.resume(throwing: MacLinkError.timeout)
        }
        defer { timeout.cancel() }
        return try await withCheckedThrowingContinuation { photoWaiters[id] = $0 }
    }

    func fetchActivity() async throws -> MacActivity {
        try send(.requestActivity)
        let timeout = Task { [weak self] in
            try? await Task.sleep(for: .seconds(8))
            guard !Task.isCancelled, let self, !self.activityWaiters.isEmpty else { return }
            let waiters = self.activityWaiters
            self.activityWaiters = []
            waiters.forEach { $0.resume(throwing: MacLinkError.timeout) }
        }
        defer { timeout.cancel() }
        return try await withCheckedThrowingContinuation { activityWaiters.append($0) }
    }
}

extension MacActivity {
    init(_ report: ActivityReport) {
        let palettes: [Palette] = [.blue, .cyan, .green, .orange, .pink, .amber]
        self.init(
            activeApp: report.activeApp,
            activeWindow: report.activeWindow,
            usage: report.usage.enumerated().map { i, app in
                AppUsage(name: app.name, minutes: app.minutes, palette: palettes[i % palettes.count])
            },
            updatedAt: report.updatedAt
        )
    }
}

// MARK: - Mac simulada

/// Mac de mentira para probar toda la app sin la app de la Mac.
final class SimulatedMacConnection: MacConnection {
    let macName: String
    let isOnline = true
    let isSimulated = true
    let connectionText = "Modo demostración (Mac simulada)"
    let cloudReady = false
    let alertsReady = false
    let cloudDiagnosis = ""
    var onEvent: ((LinkMessage) -> Void)?
    var onCloudEvent: ((LinkMessage) -> Void)?
    func refreshCloud() async {}
    var onStateChange: (() -> Void)?
    private var activity: MacActivity

    init(macName: String = "Mac de demostración") {
        self.macName = macName
        self.activity = MacActivity(
            activeApp: "Xcode",
            activeWindow: "IdentityFaceApp.swift",
            usage: [
                AppUsage(name: "Xcode", minutes: 95, palette: .blue),
                AppUsage(name: "Safari", minutes: 40, palette: .cyan),
                AppUsage(name: "WhatsApp", minutes: 12, palette: .green),
            ],
            updatedAt: .now
        )
    }

    func start() { onStateChange?() }
    func stop() {}
    func setLocked(_ part: MacPart, locked: Bool) async throws { try await latency() }
    func lockEntireMac() async throws { try await latency() }
    func unlock() async throws { try await latency() }
    func show(message: String) async throws { try await latency() }
    func decide(eventID: UUID, accept: Bool) async throws { try await latency() }
    func syncFaces(_ profiles: [FaceProfile], threshold: Double) {}

    func takePhoto() async throws -> CapturedPhoto {
        try await latency(0.6)
        return CapturedPhoto(date: .now, subject: .owner, personName: nil)
    }

    func fetchActivity() async throws -> MacActivity {
        try await latency()
        let windows: [(String, String)] = [
            ("Xcode", "IdentityFaceApp.swift"),
            ("Safari", "developer.apple.com"),
            ("WhatsApp", "Chats"),
        ]
        let pick = windows.randomElement()!
        activity.activeApp = pick.0
        activity.activeWindow = pick.1
        if let i = activity.usage.firstIndex(where: { $0.name == pick.0 }) {
            activity.usage[i].minutes += Int.random(in: 1...4)
        }
        activity.usage.sort { $0.minutes > $1.minutes }
        activity.updatedAt = .now
        return activity
    }

    private func latency(_ seconds: Double = 0.25) async throws {
        try await Task.sleep(for: .seconds(seconds))
    }
}
