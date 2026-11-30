import AppKit
import Observation
import ServiceManagement
import SwiftUI

/// Por qué está bloqueada la pantalla.
enum LockReason {
    case intruder
    case manual
}

/// Resultado de "Probar reconocimiento" (sin bloquear).
struct TestResult {
    let text: String
    let ok: Bool
    let photo: NSImage?
}

/// El cerebro de la app de la Mac.
///
/// Flujo: el usuario pone su contraseña de macOS → FaceApp se abre (o la pantalla se desbloquea)
/// → toma una foto → la compara con Dueño y Familia → si no coincide, bloquea todo y avisa al iPhone.
@Observable
final class Agent {
    static let shared = Agent()

    // Estado visible
    private(set) var pairing: PairingInfo
    /// Rostros guardados por iPhone (cada uno solo reemplaza los suyos).
    private(set) var faceSources: [FaceSource] = []
    /// Todos los rostros de todos los iPhones vinculados.
    var profiles: [FaceProfile] { faceSources.flatMap(\.profiles) }
    private(set) var threshold: Double = Double(FaceCore.defaultThreshold)
    private(set) var status: MacStatus = .protected
    private(set) var lockedParts: Set<MacPart> = []
    private(set) var lockReason: LockReason?
    private(set) var pendingEvent: LoginReport?
    private(set) var phonesConnected = 0
    private(set) var phoneName: String?
    private(set) var lastCheck: String = "Todavía no se ha verificado a nadie."
    private(set) var lockScreenNote: String?
    private(set) var lastMessage: String?
    var testResult: TestResult?
    var isTesting = false

    let macName = Host.current().localizedName ?? "Mac"

    private let server = LinkServer()
    /// Relevo por iCloud para cuando el iPhone está fuera de la red Wi-Fi.
    private var cloud: CloudChannel
    private(set) var cloudStatus = "Conectando con iCloud…"
    /// Alerta de intruso que todavía no se pudo subir a iCloud (se reintenta al volver internet).
    private var cloudOutbox: LoginReport?
    // Intentos del código de desbloqueo (para que no se pueda adivinar).
    private var failedCodeAttempts = 0
    private(set) var codeLockedUntil: Date?
    private(set) var cloudOK = false
    var cloudTestNote: String?
    private let camera = CameraCapture()
    private let lock = LockController()
    private let activity = ActivityTracker()
    private let messagePanel = FloatingPanel()
    private let welcomePanel = FloatingPanel()
    private var settingsWindow: NSWindow?
    private var isChecking = false
    private var started = false

    private let folder: URL = {
        let url = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appending(path: "IdentityFaceMac")
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        return url
    }()
    private var facesURL: URL { folder.appending(path: "faces.json") }
    private var pairingURL: URL { folder.appending(path: "pairing.json") }
    private var intrudersFolder: URL { folder.appending(path: "Intrusos") }

    var ownerName: String { profiles.first { $0.role == .owner }?.name ?? "el dueño" }
    var ownerHasFace: Bool { profiles.contains { $0.role == .owner && !$0.featurePrints.isEmpty } }
    var peopleWithFaces: Int { profiles.filter { !$0.featurePrints.isEmpty }.count }

    private init() {
        let folder = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appending(path: "IdentityFaceMac")
        let loaded: PairingInfo
        if let raw = try? Data(contentsOf: folder.appending(path: "pairing.json")),
           let saved = try? JSONDecoder().decode(PairingInfo.self, from: raw) {
            loaded = saved
        } else {
            loaded = Self.newPairing(name: Host.current().localizedName ?? "Mac")
        }
        pairing = loaded
        cloud = CloudChannel(pairing: loaded, inboxType: CloudRelay.commandType, maxAge: 600)
    }

    // MARK: - Arranque

    func start() {
        guard !started else { return }
        started = true
        savePairing()
        loadFaces()
        activity.start()

        server.onReady = { [weak self] channel in self?.phoneConnected(channel) }
        server.onMessage = { [weak self] message, channel in self?.handle(message, from: channel) }
        server.onCountChange = { [weak self] n in
            self?.phonesConnected = n
            if n == 0 { self?.phoneName = nil }
        }
        server.start(pairing: pairing)

        #if DEBUG
        lock.onDebugEscape = { [weak self] in self?.unlock(note: "Escape de desarrollo") }
        #endif

        // Pantalla desbloqueada con la contraseña (o cambio rápido de usuario) → verificar.
        DistributedNotificationCenter.default().addObserver(forName: NSNotification.Name("com.apple.screenIsUnlocked"), object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.scheduleCheck() }
        }
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.sessionDidBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.scheduleCheck() }
        }

        if !ownerHasFace {
            openSettings()
        }
        // La app se abre al iniciar sesión: verificar a quien acaba de entrar.
        scheduleCheck()

        Task { await cloudLoop() }
    }

    private func scheduleCheck() {
        Task {
            try? await Task.sleep(for: .seconds(1.5))
            await checkWhoIsHere()
        }
    }

    // MARK: - Verificación de rostro

    /// Toma la foto y decide. Si nadie tiene rostro registrado, no bloquea (para no dejar fuera al dueño).
    func checkWhoIsHere() async {
        guard ownerHasFace else {
            lastCheck = "Sin verificar: primero registra tu rostro en el iPhone y vincúlalo."
            return
        }
        guard !isChecking, !lock.isScreenLocked else { return }
        isChecking = true
        defer { isChecking = false }
        status = .scanning
        sendStatus()

        do {
            let image = try await camera.capture()
            let profiles = self.profiles
            let threshold = Float(self.threshold)
            let result: (profile: FaceProfile?, distance: Float, photo: CGImage)
            do {
                result = try await Task.detached {
                    let sample = try FaceCore.analyze(image, allowMultiple: true)
                    let match = FaceCore.bestMatch(for: sample.featurePrint, among: profiles, threshold: threshold)
                    return (match.profile, match.distance, image)
                }.value
            } catch FaceAnalyzerError.noFace {
                intruder(photo: image, note: "No se vio ningún rostro frente a la cámara.")
                return
            }

            if let person = result.profile {
                welcome(person, distance: result.distance)
            } else {
                intruder(photo: result.photo, note: String(format: "El rostro no coincide (distancia %.2f).", result.distance))
            }
        } catch CameraError.denied {
            // Sin permiso de cámara no se puede verificar: se avisa pero no se bloquea.
            status = .protected
            lastCheck = "No se pudo verificar: falta el permiso de cámara."
            sendStatus()
            server.broadcast(.login(LoginReport(id: UUID(), date: .now, note: "La Mac no tiene permiso de cámara.")))
        } catch {
            status = .protected
            lastCheck = "No se pudo verificar: \(error.localizedDescription)"
            sendStatus()
        }
    }

    private func welcome(_ person: FaceProfile, distance: Float) {
        status = .protected
        lastCheck = "\(person.name) entró · \(Self.clock(.now))"
        sendStatus()
        server.broadcast(.login(LoginReport(id: UUID(), date: .now, personID: person.id, personName: person.name,
                                            role: person.role, distance: Double(distance))))
        welcomePanel.show(autoHideAfter: 2.5) {
            Label("Bienvenido, \(person.name)", systemImage: "checkmark")
                .font(.system(size: 14, weight: .semibold))
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .background(Color(red: 0.19, green: 0.82, blue: 0.35), in: Capsule())
                .foregroundStyle(Color(red: 0.02, green: 0.14, blue: 0.06))
                .padding(8)
        }
    }

    private func intruder(photo: CGImage?, note: String) {
        let small = photo.map { FaceCore.resized($0, maxSide: 720) }
        let jpeg = small.flatMap { FaceCore.jpeg($0, quality: 0.75) }
        let report = LoginReport(id: UUID(), date: .now, photoJPEG: jpeg, note: note, lockedMac: true)
        if let jpeg {
            try? FileManager.default.createDirectory(at: intrudersFolder, withIntermediateDirectories: true)
            try? jpeg.write(to: intrudersFolder.appending(path: "\(report.id.uuidString).jpg"))
        }
        pendingEvent = report
        lastCheck = "Rostro desconocido · \(Self.clock(.now))"
        lockScreen(reason: .intruder)
        server.broadcast(.login(report))
        // Por iCloud también, para que llegue la notificación push aunque el iPhone esté fuera de casa.
        // Si no hay internet, se queda guardada y se manda en cuanto vuelva.
        cloudOutbox = report
        Task { await flushCloudOutbox() }
    }

    /// Código de desbloqueo del iPhone (funciona sin internet). Tras 5 fallos espera 1 min, luego 2, 4…
    func unlockWithCode(_ code: String) -> String? {
        if let until = codeLockedUntil, until > .now {
            return "Demasiados intentos. Espera \(Int(until.timeIntervalSinceNow.rounded(.up))) segundos."
        }
        guard OfflineCode.verify(code, pairingKey: pairing.key) else {
            failedCodeAttempts += 1
            if failedCodeAttempts >= 5 {
                let minutes = pow(2.0, Double(failedCodeAttempts - 5))
                codeLockedUntil = Date().addingTimeInterval(min(minutes, 60) * 60)
                return "Código incorrecto. Espera \(Int(min(minutes, 60))) min antes de intentar otra vez."
            }
            return "Código incorrecto. Te quedan \(5 - failedCodeAttempts) intentos."
        }
        failedCodeAttempts = 0
        codeLockedUntil = nil
        if let pendingEvent {
            trashPhoto(of: pendingEvent.id)
            cloudOutbox = nil
        }
        unlock(note: "Desbloqueada con el código del iPhone · \(Self.clock(.now))")
        return nil
    }

    /// Botón "Soy yo" de la pantalla de bloqueo: vuelve a tomar la foto.
    func retryFromLockScreen() async {
        lockScreenNote = "Mirando a la cámara…"
        do {
            let image = try await camera.capture()
            let profiles = self.profiles
            let threshold = Float(self.threshold)
            let match = try await Task.detached {
                let sample = try FaceCore.analyze(image, allowMultiple: true)
                return FaceCore.bestMatch(for: sample.featurePrint, among: profiles, threshold: threshold)
            }.value
            if let person = match.profile {
                if let pendingEvent { trashPhoto(of: pendingEvent.id) }
                unlock(note: nil)
                welcome(person, distance: match.distance)
            } else {
                lockScreenNote = "No te reconocí. Pide que te acepten desde el iPhone."
            }
        } catch {
            lockScreenNote = error.localizedDescription
        }
    }

    // MARK: - Bloqueo

    private func lockScreen(reason: LockReason) {
        lockReason = reason
        lockScreenNote = nil
        status = .locked
        lock.lockScreen { LockScreenView().environment(Agent.shared) }
        // Al bloquear por intruso también se activan todos los bloqueos parciales.
        if reason == .intruder {
            lock.apply(parts: Set(MacPart.allCases))
        }
        sendStatus()
    }

    private func unlock(note: String?) {
        lock.unlockScreen()
        lock.apply(parts: lockedParts)
        lockReason = nil
        pendingEvent = nil
        status = .protected
        if let note { lastCheck = note }
        sendStatus()
    }

    /// Al aceptar a alguien, su foto se manda a la Papelera.
    private func trashPhoto(of id: UUID) {
        let url = intrudersFolder.appending(path: "\(id.uuidString).jpg")
        if FileManager.default.fileExists(atPath: url.path) {
            try? FileManager.default.trashItem(at: url, resultingItemURL: nil)
        }
    }

    // MARK: - Mensajes del iPhone

    private func phoneConnected(_ channel: LinkChannel) {
        channel.send(.status(statusReport()))
        if let pendingEvent { channel.send(.login(pendingEvent)) }
    }

    private func flushCloudOutbox() async {
        guard let report = cloudOutbox else { return }
        do {
            try await cloud.send(.login(report), as: CloudRelay.intruderType, id: report.id)
            if cloudOutbox?.id == report.id { cloudOutbox = nil }
        } catch {
            // Sin internet: se reintenta en la siguiente vuelta de cloudLoop.
        }
    }

    /// Lee las órdenes del iPhone que llegan por iCloud (cada 3 s si está bloqueada, si no cada 10 s).
    private func cloudLoop() async {
        while true {
            if await cloud.isAvailable() {
                await flushCloudOutbox()
                do {
                    for item in try await cloud.fetchNew() {
                        handle(item.message, from: nil)
                    }
                    cloudOK = true
                    cloudStatus = "Conectado a iCloud"
                } catch {
                    cloudOK = false
                    cloudStatus = "iCloud: \(error.localizedDescription)"
                }
            } else {
                cloudOK = false
                cloudStatus = cloud.lastProblem ?? "iCloud no disponible"
            }
            let fast = pendingEvent != nil || lock.isScreenLocked
            try? await Task.sleep(for: .seconds(fast ? 3 : 10))
        }
    }

    /// Manda una alerta de prueba al iPhone por iCloud (no bloquea nada).
    func sendTestAlert() async {
        cloudTestNote = "Enviando…"
        let report = LoginReport(id: UUID(), date: .now, note: "Prueba de alerta desde tu Mac. ¡Funciona!")
        do {
            try await cloud.send(.login(report), as: CloudRelay.intruderType, id: report.id)
            cloudTestNote = "Enviada. Debe llegarte una notificación al iPhone en unos segundos."
        } catch {
            cloudTestNote = "No se pudo enviar: \(error.localizedDescription)"
        }
    }

    /// `channel` es nil cuando la orden llegó por iCloud (entonces no hay a quién responder fotos ni actividad).
    private func handle(_ message: LinkMessage, from channel: LinkChannel?) {
        switch message {
        case .hello(let name):
            phoneName = name

        case .syncFaces(let profiles, let threshold, let deviceID, let deviceName):
            mergeFaces(profiles, from: deviceID, deviceName: deviceName)
            self.threshold = threshold
            saveFaces()
            sendStatus()

        case .setLocked(let part, let locked):
            if locked { lockedParts.insert(part) } else { lockedParts.remove(part) }
            if !lock.isScreenLocked { lock.apply(parts: lockedParts) }
            sendStatus()

        case .lockAll:
            lockScreen(reason: .manual)

        case .unlock:
            unlock(note: "Desbloqueada desde el iPhone · \(Self.clock(.now))")

        case .showMessage(let text):
            showMessage(text)

        case .takePhoto(let requestID):
            guard let channel else { return }
            Task {
                do {
                    let image = try await camera.capture()
                    let jpeg = FaceCore.jpeg(FaceCore.resized(image, maxSide: 900), quality: 0.75)
                    let profiles = self.profiles
                    let threshold = Float(self.threshold)
                    let name = await Task.detached { () -> String? in
                        guard let sample = try? FaceCore.analyze(image, allowMultiple: true) else { return nil }
                        return FaceCore.bestMatch(for: sample.featurePrint, among: profiles, threshold: threshold).profile?.name
                    }.value
                    channel.send(.photo(requestID: requestID, jpeg: jpeg, personName: name, error: nil))
                } catch {
                    channel.send(.photo(requestID: requestID, jpeg: nil, personName: nil, error: error.localizedDescription))
                }
            }

        case .requestActivity:
            channel?.send(.activity(activity.report()))

        case .decision(let eventID, let accept):
            guard pendingEvent?.id == eventID else { return }
            if accept {
                trashPhoto(of: eventID)
                unlock(note: "Persona aceptada desde el iPhone · \(Self.clock(.now))")
            } else {
                // Sigue bloqueada; la foto se queda guardada.
                pendingEvent = nil
                lockScreenNote = "\(ownerName) rechazó el acceso desde su iPhone."
                sendStatus()
            }

        case .status, .login, .photo, .activity:
            break // mensajes que solo manda la Mac
        }
    }

    private func showMessage(_ text: String) {
        lastMessage = text
        if lock.isScreenLocked { return } // se ve dentro de la pantalla de bloqueo
        let owner = ownerName
        messagePanel.show {
            VStack(spacing: 10) {
                Text("Mensaje de \(owner) · iPhone").font(.caption).foregroundStyle(.secondary)
                Text(text).font(.title3.weight(.semibold)).multilineTextAlignment(.center)
                Button("OK") { [weak self] in self?.messagePanel.hide() }
                    .keyboardShortcut(.defaultAction)
            }
            .padding(20)
            .frame(minWidth: 280, maxWidth: 420)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
            .padding(10)
        }
    }

    private func statusReport() -> StatusReport {
        StatusReport(macName: macName, status: status, lockedParts: Array(lockedParts),
                     pendingEventID: pendingEvent?.id, facesWithPhotos: peopleWithFaces,
                     cameraAllowed: CameraCapture.isAuthorized,
                     accessibilityAllowed: LockController.accessibilityAllowed)
    }

    private func sendStatus() {
        server.broadcast(.status(statusReport()))
    }

    // MARK: - Ajustes

    var launchAtLogin: Bool {
        get { SMAppService.mainApp.status == .enabled }
        set {
            do {
                if newValue { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            } catch {
                lastCheck = "No se pudo cambiar el inicio automático: \(error.localizedDescription)"
            }
        }
    }

    var notificationsProblem: String? { lock.notificationsProblem }
    var networkProblem: String? { server.listenerProblem }

    /// Genera una llave nueva: el iPhone vinculado deja de funcionar hasta escanear el código otra vez.
    func resetPairing() {
        pairing = Self.newPairing(name: macName)
        savePairing()
        server.start(pairing: pairing)
        cloud = CloudChannel(pairing: pairing, inboxType: CloudRelay.commandType, maxAge: 600)
    }

    /// Prueba la cámara y el reconocimiento sin bloquear nada.
    func testRecognition() async {
        isTesting = true
        defer { isTesting = false }
        do {
            let image = try await camera.capture()
            let profiles = self.profiles
            let threshold = Float(self.threshold)
            let preview = NSImage(cgImage: FaceCore.resized(image, maxSide: 400), size: .zero)
            do {
                let match = try await Task.detached {
                    let sample = try FaceCore.analyze(image, allowMultiple: true)
                    return FaceCore.bestMatch(for: sample.featurePrint, among: profiles, threshold: threshold)
                }.value
                if let p = match.profile {
                    testResult = TestResult(text: String(format: "Te reconoció: %@ (distancia %.2f)", p.name, match.distance), ok: true, photo: preview)
                } else if match.distance.isFinite {
                    testResult = TestResult(text: String(format: "No reconocido (distancia %.2f, límite %.2f)", match.distance, threshold), ok: false, photo: preview)
                } else {
                    testResult = TestResult(text: "Se vio un rostro, pero todavía no hay rostros registrados desde el iPhone.", ok: false, photo: preview)
                }
            } catch {
                testResult = TestResult(text: error.localizedDescription, ok: false, photo: preview)
            }
        } catch {
            testResult = TestResult(text: error.localizedDescription, ok: false, photo: nil)
        }
    }

    func openSettings() {
        if settingsWindow == nil {
            let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 520, height: 640),
                                  styleMask: [.titled, .closable, .miniaturizable], backing: .buffered, defer: false)
            window.title = "FaceApp Mac"
            window.isReleasedWhenClosed = false
            window.contentView = NSHostingView(rootView: SettingsView().environment(self))
            window.center()
            settingsWindow = window
        }
        NSApp.activate(ignoringOtherApps: true)
        settingsWindow?.makeKeyAndOrderFront(nil)
    }

    // MARK: - Guardado

    /// Reemplaza solo los rostros de ese iPhone. Si otra fuente tenía a la misma persona
    /// (mismo id), se queda la versión de este iPhone para no duplicarla.
    private func mergeFaces(_ incoming: [FaceProfile], from deviceID: String, deviceName: String) {
        let ids = Set(incoming.map(\.id))
        var sources = faceSources.filter { $0.deviceID != deviceID }
        for i in sources.indices {
            sources[i].profiles.removeAll { ids.contains($0.id) }
        }
        sources.removeAll { $0.profiles.isEmpty }
        if !incoming.isEmpty {
            sources.append(FaceSource(deviceID: deviceID, deviceName: deviceName, profiles: incoming, updatedAt: .now))
        }
        faceSources = sources.sorted { $0.updatedAt < $1.updatedAt }
    }

    /// Borra de la Mac los rostros que mandó un iPhone.
    func forgetFaces(from source: FaceSource) {
        faceSources.removeAll { $0.deviceID == source.deviceID }
        saveFaces()
        sendStatus()
    }

    private struct SavedFaces: Codable {
        var sources: [FaceSource]?
        /// Formato viejo: una sola lista para todos los iPhones.
        var profiles: [FaceProfile]?
        var threshold: Double
    }

    private func loadFaces() {
        guard let raw = try? Data(contentsOf: facesURL), let saved = try? JSONDecoder().decode(SavedFaces.self, from: raw) else { return }
        if let sources = saved.sources {
            faceSources = sources
        } else if let old = saved.profiles, !old.isEmpty {
            // Se conserva hasta que el iPhone vuelva a mandar sus rostros (mismos ids → se reemplazan).
            faceSources = [FaceSource(deviceID: "anterior", deviceName: "iPhone (antes de esta versión)", profiles: old, updatedAt: .distantPast)]
        }
        threshold = saved.threshold
    }

    private func saveFaces() {
        guard let raw = try? JSONEncoder().encode(SavedFaces(sources: faceSources, profiles: nil, threshold: threshold)) else { return }
        try? raw.write(to: facesURL, options: .atomic)
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: facesURL.path)
    }

    private func savePairing() {
        guard let raw = try? JSONEncoder().encode(pairing) else { return }
        try? raw.write(to: pairingURL, options: .atomic)
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: pairingURL.path)
    }

    private static func newPairing(name: String) -> PairingInfo {
        let id = String(UUID().uuidString.prefix(8)).lowercased()
        let key = Data((0..<32).map { _ in UInt8.random(in: .min ... .max) })
        return PairingInfo(macID: "faceapp-\(id)", macName: name, key: key)
    }

    static func clock(_ date: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "es_GT")
        f.dateFormat = "h:mm a"
        return f.string(from: date)
    }
}
