import Foundation
import Observation
import UIKit

/// Todo lo que la app guarda en el iPhone. Empieza vacío: solo existe el dueño, sin fotos.
struct AppData: Codable {
    /// Versión 1 = datos de ejemplo del prototipo. Versión 2 = datos reales del usuario.
    static let currentVersion = 2
    var schemaVersion = AppData.currentVersion

    var ownerName = "Javier"
    var macName = "MacBook Pro de Javier"

    var macStatus: MacStatus = .protected
    var lockedParts: Set<MacPart> = []
    var currentMessage: MacMessage?
    var messages: [MacMessage] = []

    var people: [Person] = [Person(name: "Javier", relation: "Dueño", role: .owner, palette: .blue)]
    var entries: [LoginEntry] = []
    var photos: [CapturedPhoto] = []
    var pendingPhotoID: UUID?

    var activity = MacActivity(activeApp: "—", activeWindow: "Sin conexión", usage: [], updatedAt: .now)
    var usageByDay: [String: DayUsage] = [:]

    var savings: Double = 0
    var checking: Double = 0
    var cardLast4 = ""
    var movements: [Movement] = []
    var subscriptions: [Subscription] = []

    var matchThreshold: Double = Double(FaceAnalyzer.defaultThreshold)
    /// Quetzales por cada dólar (para las suscripciones en dólares).
    var usdRate: Double = 7.70

    init() {}

    /// Lectura tolerante: si en una versión futura se agrega o cambia un campo,
    /// se usa su valor por defecto en vez de borrar todo (y perder los rostros guardados).
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        func read<T: Decodable>(_ key: CodingKeys, _ fallback: T) -> T {
            ((try? c.decodeIfPresent(T.self, forKey: key)) ?? nil) ?? fallback
        }
        let d = AppData()
        schemaVersion = read(.schemaVersion, 1)
        ownerName = read(.ownerName, d.ownerName)
        macName = read(.macName, d.macName)
        macStatus = read(.macStatus, d.macStatus)
        lockedParts = read(.lockedParts, d.lockedParts)
        currentMessage = read(.currentMessage, d.currentMessage)
        messages = read(.messages, d.messages)
        people = read(.people, d.people)
        entries = read(.entries, d.entries)
        photos = read(.photos, d.photos)
        pendingPhotoID = read(.pendingPhotoID, d.pendingPhotoID)
        activity = read(.activity, d.activity)
        usageByDay = read(.usageByDay, d.usageByDay)
        savings = read(.savings, d.savings)
        checking = read(.checking, d.checking)
        cardLast4 = read(.cardLast4, d.cardLast4)
        movements = read(.movements, d.movements)
        subscriptions = read(.subscriptions, d.subscriptions)
        matchThreshold = read(.matchThreshold, d.matchThreshold)
        usdRate = read(.usdRate, d.usdRate)
    }
}

/// A quién simular cuando "alguien pone la contraseña" en la Mac.
enum Visitor: Hashable {
    case person(Person)
    case stranger
    case image(UIImage)
}

@Observable
final class AppStore {
    /// Una sola instancia para la app y para las acciones de Atajos.
    static let shared = AppStore()

    // MARK: Estado guardado
    var data: AppData {
        didSet {
            save()
            syncFacesIfNeeded()
        }
    }

    // MARK: Estado de la interfaz (no se guarda)
    var selectedTab: AppTab = .home
    var showIntruderAlert = false
    var showBanner = false
    var showMacSimulator = false
    var toast: String?
    /// Nombre que aparece en la Mac como "Bienvenido, …".
    var welcomeName: String?
    var isBusy = false
    /// Estado de la conexión con la Mac (para que las pantallas se actualicen).
    private(set) var macOnline = false
    private(set) var connectionText = ""
    private(set) var macReport: StatusReport?
    /// Estado de las alertas por iCloud (se actualiza con la conexión).
    private(set) var cloudDiagnosis = ""
    private(set) var alertsReady = false

    private(set) var mac: MacConnection
    private var lastSynced: ([FaceProfile], Double)?
    private static let pairingAccount = PairingInfo.keychainAccount
    private let fileURL: URL
    private let inMemory: Bool
    private var toastTask: Task<Void, Never>?

    init(mac: MacConnection? = nil, inMemory: Bool = false) {
        if let mac {
            self.mac = mac
        } else if !inMemory, let pairing = Keychain.loadCodable(PairingInfo.self, account: Self.pairingAccount) {
            // Se vuelve a guardar para que quede en el llavero compartido con la extensión de notificaciones.
            Keychain.saveCodable(pairing, account: Self.pairingAccount)
            self.mac = NetworkMacConnection(pairing: pairing)
        } else {
            self.mac = SimulatedMacConnection()
        }
        self.inMemory = inMemory
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        fileURL = dir.appending(path: "identity-faceapp.json")
        if !inMemory { Self.moveDataIfNeeded(fileURL: fileURL) }

        var loaded = AppData()
        if !inMemory, let raw = try? Data(contentsOf: fileURL), let saved = try? JSONDecoder().decode(AppData.self, from: raw),
           saved.schemaVersion >= AppData.currentVersion {
            // Lo guardado con la versión 1 eran datos de ejemplo del prototipo: se descartan.
            loaded = saved
        }
        if !loaded.people.contains(where: { $0.role == .owner }) {
            loaded.people.insert(Person(name: loaded.ownerName, relation: "Dueño", role: .owner, palette: .blue), at: 0)
        }
        // Un límite muy estricto deja fuera al propio dueño (la cámara de la Mac ve distinto a la del iPhone).
        if loaded.matchThreshold < 0.30 { loaded.matchThreshold = 0.45 }
        data = loaded
        save()

        NotificationService.shared.onDecision = { [weak self] id, accept in
            guard let self else { return }
            if self.data.pendingPhotoID == id {
                self.decide(accept: accept)
            } else {
                // Respondiste desde la notificación antes de que la app viera el evento.
                self.perform { try await self.mac.decide(eventID: id, accept: accept) }
                Task {
                    await self.mac.refreshCloud()
                    if self.data.pendingPhotoID == id { self.decide(accept: accept) }
                }
            }
        }
        NotificationService.shared.onOpenAlert = { [weak self] in
            guard let self else { return }
            Task {
                if self.data.pendingPhotoID == nil { await self.mac.refreshCloud() }
                guard self.data.pendingPhotoID != nil else { return }
                self.showBanner = false
                self.showIntruderAlert = true
            }
        }
        NotificationService.shared.onRemotePush = { [weak self] in
            Task { await self?.mac.refreshCloud() }
        }
        attach()
    }

    // MARK: - Conexión con la Mac

    var isPaired: Bool { !mac.isSimulated }

    /// Llave de vinculación (para el código de desbloqueo sin internet).
    var pairingKey: Data? { (mac as? NetworkMacConnection)?.pairing.key }

    private func attach() {
        mac.onStateChange = { [weak self] in
            guard let self else { return }
            let wasOnline = self.macOnline
            self.macOnline = self.mac.isOnline
            self.connectionText = self.mac.connectionText
            self.cloudDiagnosis = self.mac.cloudDiagnosis
            self.alertsReady = self.mac.alertsReady
            if self.macOnline && !wasOnline {
                self.lastSynced = nil
                self.syncFacesIfNeeded()
                Task { await self.refreshActivity() }
            }
        }
        mac.onEvent = { [weak self] message in self?.handle(message) }
        mac.onCloudEvent = { [weak self] message in self?.handle(message, fromCloud: true) }
        mac.start()
        macOnline = mac.isOnline
        connectionText = mac.connectionText
    }

    /// Botón "Revisar iCloud": vuelve a verificar todo y busca alertas pendientes.
    func recheckCloud() async {
        if let network = mac as? NetworkMacConnection { await network.checkCloudSetup() }
        await mac.refreshCloud()
        cloudDiagnosis = mac.cloudDiagnosis
        alertsReady = mac.alertsReady
    }

    /// Vincula la Mac con los datos del código QR.
    func pair(with info: PairingInfo) {
        Keychain.saveCodable(info, account: Self.pairingAccount)
        mac.stop()
        mac = NetworkMacConnection(pairing: info)
        data.macName = info.macName
        data.macStatus = .protected
        data.lockedParts = []
        attach()
        flash("Vinculado con \(info.macName).")
    }

    func unpair() {
        Keychain.delete(account: Self.pairingAccount)
        mac.stop()
        mac = SimulatedMacConnection()
        macReport = nil
        data.macStatus = .protected
        data.lockedParts = []
        attach()
        flash("Mac desvinculada.")
    }

    /// Manda los rostros a la Mac cuando cambian (o al conectarse).
    private func syncFacesIfNeeded() {
        guard macOnline, !mac.isSimulated else { return }
        let profiles = data.people.map(\.faceProfile)
        if let lastSynced, lastSynced.0 == profiles, lastSynced.1 == data.matchThreshold { return }
        lastSynced = (profiles, data.matchThreshold)
        mac.syncFaces(profiles, threshold: data.matchThreshold)
    }

    /// Lo que manda la Mac real. `fromCloud`: llegó por iCloud (iOS ya mostró la notificación push).
    private func handle(_ message: LinkMessage, fromCloud: Bool = false) {
        switch message {
        case .status(let report):
            macReport = report
            data.macName = report.macName
            data.macStatus = report.status
            data.lockedParts = Set(report.lockedParts)
            if report.pendingEventID == nil, data.pendingPhotoID != nil {
                // Ya se decidió (en la Mac con el rostro del dueño, o desde otro lado).
                if let i = data.entries.firstIndex(where: { $0.photoID == data.pendingPhotoID && $0.kind == .pending }) {
                    data.entries[i].kind = report.status == .locked ? .rejected : .accepted
                }
                data.pendingPhotoID = nil
                showBanner = false
                showIntruderAlert = false
            }

        case .login(let report):
            if let name = report.personName {
                let kind: EntryKind = report.role == .owner ? .recognized : .family
                data.entries.insert(LoginEntry(date: report.date, title: "\(name) entró", kind: kind), at: 0)
                recordLogin(on: report.date)
            } else if report.lockedMac {
                guard !data.photos.contains(where: { $0.id == report.id }) else {
                    if data.pendingPhotoID == report.id { showBanner = true }
                    return
                }
                data.photos.insert(CapturedPhoto(id: report.id, date: report.date, subject: .unknown, imageData: report.photoJPEG), at: 0)
                data.pendingPhotoID = report.id
                data.macStatus = .locked
                data.entries.insert(LoginEntry(date: report.date, title: "Rostro desconocido", kind: .pending, photoID: report.id), at: 0)
                showBanner = true
                if !fromCloud {
                    NotificationService.shared.notifyIntruder(photoID: report.id, macName: data.macName, photo: report.photoJPEG)
                }
            } else if let note = report.note {
                flash(note)
            }

        case .activity(let report):
            apply(MacActivity(report))

        default:
            break
        }
    }

    private func recordLogin(on date: Date) {
        let key = DateText.dayKey(date)
        var day = data.usageByDay[key] ?? DayUsage(hours: 0, firstLogin: nil, sleep: nil, topApps: [])
        if day.firstLogin == nil { day.firstLogin = date }
        data.usageByDay[key] = day
    }

    private func perform(_ action: @escaping () async throws -> Void) {
        Task {
            do { try await action() } catch { flash(error.localizedDescription) }
        }
    }

    // MARK: - Mudanza al identificador nuevo

    /// La app cambió de identificador (com.javieralvizures.identityface → com.javieralvizures.faceapp)
    /// para que iOS deje de mostrar el ícono en blanco que guardó en caché. La app vieja deja una copia
    /// de sus datos en una carpeta compartida y la nueva la toma la primera vez que abre.
    static let oldBundleID = "com.javieralvizures.identityface"
    private static let sharedGroup = "group.com.javieralvizures.faceapp"
    private static let deviceIDKey = "faceapp-device-id"

    private static func moveDataIfNeeded(fileURL: URL) {
        let fm = FileManager.default
        guard let group = fm.containerURL(forSecurityApplicationGroupIdentifier: sharedGroup) else { return }
        let folder = group.appending(path: "Library/Mudanza")
        try? fm.createDirectory(at: folder, withIntermediateDirectories: true)
        let dataCopy = folder.appending(path: "mudanza.json")
        let deviceCopy = folder.appending(path: "mudanza-device-id.txt")
        if Bundle.main.bundleIdentifier == oldBundleID {
            // App vieja: deja (o actualiza) la copia cada vez que abre.
            if let raw = try? Data(contentsOf: fileURL) {
                try? raw.write(to: dataCopy, options: [.atomic, .completeFileProtection])
            }
            try? Data(NetworkMacConnection.deviceID.utf8).write(to: deviceCopy, options: .atomic)
        } else if !fm.fileExists(atPath: fileURL.path), let raw = try? Data(contentsOf: dataCopy) {
            // App nueva, primera vez: toma los datos y el id del iPhone (así la Mac reconoce sus rostros).
            try? raw.write(to: fileURL, options: [.atomic, .completeFileProtection])
            if let id = try? String(contentsOf: deviceCopy, encoding: .utf8), !id.isEmpty {
                UserDefaults.standard.set(id, forKey: deviceIDKey)
            }
            try? fm.removeItem(at: dataCopy)
        }
    }

    private func save() {
        guard !inMemory, let raw = try? JSONEncoder().encode(data) else { return }
        try? raw.write(to: fileURL, options: [.atomic, .completeFileProtection])
    }

    func flash(_ message: String) {
        toast = message
        toastTask?.cancel()
        toastTask = Task {
            try? await Task.sleep(for: .seconds(2.6))
            if !Task.isCancelled { toast = nil }
        }
    }

    // MARK: - Derivados

    var owner: Person? { data.people.first { $0.role == .owner } }
    var family: [Person] { data.people.filter { $0.role == .family } }
    var anyPartLocked: Bool { !data.lockedParts.isEmpty }
    var pendingPhoto: CapturedPhoto? { data.photos.first { $0.id == data.pendingPhotoID } }
    var visiblePhotos: [CapturedPhoto] { data.photos.filter { !$0.inTrash } }

    var statusText: String {
        if !mac.isSimulated && !macOnline {
            if mac.cloudReady && data.macStatus != .locked { return "Fuera de casa · alertas por iCloud" }
            if !mac.cloudReady { return "Sin conexión · \(connectionText)" }
        }
        return switch data.macStatus {
        case .scanning: "Verificando rostro…"
        case .locked: data.pendingPhotoID != nil ? "Bloqueada · esperando tu decisión" : "Bloqueada por ti"
        case .protected: anyPartLocked ? "En línea · bloqueo parcial activo" : "Protegida · en línea"
        }
    }

    // MARK: - Bloquear

    func toggle(_ part: MacPart) {
        let locked = !data.lockedParts.contains(part)
        if locked { data.lockedParts.insert(part) } else { data.lockedParts.remove(part) }
        perform { try await self.mac.setLocked(part, locked: locked) }
    }

    func lockEntireMac() {
        data.macStatus = .locked
        perform { try await self.mac.lockEntireMac() }
        flash("Mac bloqueada por completo.")
    }

    func unlockMac() {
        if data.pendingPhotoID != nil { decide(accept: true); return }
        data.macStatus = .protected
        perform { try await self.mac.unlock() }
        flash("Mac desbloqueada.")
    }

    // MARK: - Mensaje

    func send(message: String) {
        let text = message.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { flash("Escribe un mensaje primero."); return }
        let msg = MacMessage(date: .now, text: text)
        data.currentMessage = msg
        data.messages.insert(msg, at: 0)
        perform { try await self.mac.show(message: text) }
        flash("Mensaje enviado a la Mac.")
    }

    func dismissMacMessage() { data.currentMessage = nil }

    // MARK: - Foto

    func takePhoto() async {
        isBusy = true
        defer { isBusy = false }
        do {
            let photo = try await mac.takePhoto()
            data.photos.insert(photo, at: 0)
        } catch {
            flash(error.localizedDescription)
        }
    }

    func deletePhoto(_ photo: CapturedPhoto) {
        guard let i = data.photos.firstIndex(of: photo) else { return }
        data.photos[i].inTrash = true
    }

    // MARK: - Actividad

    func refreshActivity() async {
        if let activity = try? await mac.fetchActivity() {
            apply(activity)
        }
    }

    private func apply(_ activity: MacActivity) {
        data.activity = activity
        var today = data.usageByDay[DateText.dayKey(.now)] ?? DayUsage(hours: 0, firstLogin: nil, sleep: nil, topApps: [])
        today.topApps = activity.usage
        today.hours = Double(activity.totalMinutes) / 60
        data.usageByDay[DateText.dayKey(.now)] = today
    }

    // MARK: - Face ID

    /// Guarda el rostro escaneado (estilo Face ID). Reemplaza el anterior de esa persona.
    func setFace(for personID: UUID, prints: [Data], thumbnail: Data?) {
        guard let i = data.people.firstIndex(where: { $0.id == personID }), !prints.isEmpty else { return }
        data.people[i].featurePrints = prints
        data.people[i].printVersion = FaceCore.printVersion
        if let thumbnail { data.people[i].thumbnail = thumbnail }
        flash(macOnline && !mac.isSimulated ? "Rostro de \(data.people[i].name) guardado y enviado a la Mac." : "Rostro de \(data.people[i].name) guardado.")
    }

    /// Agrega a alguien de la familia con su rostro escaneado.
    func addFamilyMember(name: String, relation: String, prints: [Data], thumbnail: Data?) {
        let palettes: [Palette] = [.green, .orange, .cyan, .pink, .amber]
        data.people.append(Person(name: name, relation: relation, role: .family,
                                  palette: palettes[family.count % palettes.count],
                                  thumbnail: thumbnail, featurePrints: prints, printVersion: FaceCore.printVersion))
        flash("\(name) ahora puede entrar a tu Mac.")
    }

    func setCanEnter(_ person: Person, _ value: Bool) {
        guard let i = data.people.firstIndex(where: { $0.id == person.id }) else { return }
        data.people[i].canEnter = value
    }

    func remove(_ person: Person) {
        data.people.removeAll { $0.id == person.id }
        flash("\(person.name) ya no puede entrar.")
    }

    /// Analiza una foto y dice a quién se parece (para probar el reconocimiento).
    func identify(_ image: UIImage) async throws -> FaceMatch {
        let sample = try await FaceAnalyzer.analyze(image)
        return FaceAnalyzer.bestMatch(for: sample.featurePrint, among: data.people, threshold: Float(data.matchThreshold))
    }

    // MARK: - Inicio de sesión en la Mac

    /// Simula el flujo completo: contraseña → foto → análisis → bienvenida o bloqueo + alerta.
    func simulateLogin(_ visitor: Visitor) async {
        data.macStatus = .scanning
        welcomeName = nil
        data.currentMessage = nil
        showBanner = false
        showIntruderAlert = false

        try? await Task.sleep(for: .seconds(1.5))

        var recognized: Person?
        var imageData: Data?
        switch visitor {
        case .person(let p): recognized = p.canEnter ? p : nil
        case .stranger: recognized = nil
        case .image(let image):
            imageData = image.resized(maxSide: 600).jpegData(compressionQuality: 0.7)
            recognized = (try? await identify(image))?.person
        }

        if let person = recognized {
            data.macStatus = .protected
            let kind: EntryKind = person.role == .owner ? .recognized : .family
            data.entries.insert(LoginEntry(date: .now, title: "\(person.name) entró", kind: kind), at: 0)
            welcomeName = person.name
            Task {
                try? await Task.sleep(for: .seconds(2.4))
                welcomeName = nil
            }
        } else {
            let photo = CapturedPhoto(date: .now, subject: .unknown, imageData: imageData)
            data.photos.insert(photo, at: 0)
            data.pendingPhotoID = photo.id
            data.macStatus = .locked
            data.entries.insert(LoginEntry(date: .now, title: "Rostro desconocido", kind: .pending, photoID: photo.id), at: 0)
            showBanner = true
            NotificationService.shared.notifyIntruder(photoID: photo.id, macName: data.macName, photo: imageData)
        }
    }

    /// El dueño decide desde el iPhone. Aceptar libera la Mac y manda la foto a la papelera.
    func decide(accept: Bool) {
        guard let id = data.pendingPhotoID else { return }
        showIntruderAlert = false
        showBanner = false
        data.pendingPhotoID = nil
        if let i = data.entries.firstIndex(where: { $0.photoID == id && $0.kind == .pending }) {
            data.entries[i].kind = accept ? .accepted : .rejected
            data.entries[i].title = accept ? "Persona aceptada por ti" : "Rostro desconocido"
        }
        if accept {
            if let i = data.photos.firstIndex(where: { $0.id == id }) { data.photos[i].inTrash = true }
            data.macStatus = .protected
            flash("Mac liberada. La foto se envió a la papelera.")
        } else {
            data.macStatus = .locked
            flash("La Mac sigue bloqueada. La foto quedó guardada.")
        }
        perform { try await self.mac.decide(eventID: id, accept: accept) }
    }

    // MARK: - Bank

    var totalBalance: Double { data.savings + data.checking }

    private var thisMonth: [Movement] {
        let cal = Calendar.current
        return data.movements.filter { cal.isDate($0.date, equalTo: .now, toGranularity: .month) && !$0.isTransfer }
    }

    var monthIncome: Double { thisMonth.filter { $0.amount > 0 }.reduce(0) { $0 + $1.amount } }
    var monthExpenses: Double { thisMonth.filter { $0.amount < 0 }.reduce(0) { $0 - $1.amount } }

    var expensesByCategory: [(Category, Double)] {
        Category.expenses
            .map { cat in (cat, thisMonth.filter { $0.category == cat && $0.amount < 0 }.reduce(0) { $0 - $1.amount }) }
            .filter { $0.1 > 0 }
            .sorted { $0.1 > $1.1 }
    }

    var subscriptionsByNextPayment: [Subscription] {
        let cal = Calendar.current
        return data.subscriptions.sorted { cal.nextPayment(day: $0.day) < cal.nextPayment(day: $1.day) }
    }

    func addExpense(amount: Double, description: String, category: Category, detail: String? = nil) {
        data.checking -= amount
        data.movements.insert(Movement(name: description, category: category, date: .now, detail: detail ?? cardLabel, amount: -amount), at: 0)
        flash("Gasto de \(Money.format(amount)) guardado.")
    }

    /// Pago con tarjeta que llega solo desde la automatización de Atajos (Apple Pay o mensaje del banco).
    /// Se resta de la cuenta monetaria y la categoría se adivina por el nombre del comercio.
    @discardableResult
    func recordCardPayment(amount: Double, merchant: String?, card: String?, source: String) -> Movement {
        let name = merchant?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty ?? "Pago con tarjeta"
        let category = categoryGuess(for: name)
        let detail = [source, card?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty].compactMap { $0 }.joined(separator: " · ")
        addExpense(amount: amount, description: name, category: category, detail: detail)
        return data.movements[0]
    }

    /// Adivina la categoría por palabras del comercio.
    func categoryGuess(for merchant: String) -> Category {
        let m = merchant.lowercased().folding(options: .diacriticInsensitive, locale: nil)
        if data.subscriptions.contains(where: { m.contains($0.name.lowercased().folding(options: .diacriticInsensitive, locale: nil)) }) {
            return .suscripciones
        }
        let rules: [(Category, [String])] = [
            (.suscripciones, ["netflix", "spotify", "apple.com", "icloud", "disney", "hbo", "youtube", "prime video", "gimnasio", "gym", "chatgpt", "openai", "anthropic", "claude.ai", "xbox game pass", "playstation plus"]),
            (.comida, ["super", "walmart", "paiz", "la torre", "despensa", "pricesmart", "campero", "mcdonald", "burger", "pizza", "restaurante", "cafe", "starbucks", "pollo", "taco", "dominos", "subway", "kfc", "panaderia", "comida", "farmacia"]),
            (.transporte, ["uber", "gasolin", "puma", "shell", "texaco", "parqueo", "taxi", "indrive", "bolt", "estacion"]),
            (.entretenimiento, ["cine", "cinepolis", "cinemark", "steam", "playstation", "nintendo", "concierto", "boleto", "ticket"]),
        ]
        for (category, words) in rules where words.contains(where: { m.contains($0) }) {
            return category
        }
        return .compras
    }

    func addIncome(amount: Double, description: String) {
        data.checking += amount
        data.movements.insert(Movement(name: description, category: .ingreso, date: .now, detail: "Depósito", amount: amount), at: 0)
        flash("Ingreso de \(Money.format(amount)) guardado.")
    }

    @discardableResult
    func transferToChecking(_ amount: Double) -> String? {
        guard amount > 0 else { return "Escribe un monto válido." }
        guard amount <= data.savings else { return "No tienes suficiente en ahorros." }
        data.savings -= amount
        data.checking += amount
        data.movements.insert(Movement(name: "Transferencia desde ahorros", category: .ingreso, date: .now, detail: "A monetaria", amount: amount, isTransfer: true), at: 0)
        flash("\(Money.format(amount)) pasaron a tu cuenta monetaria.")
        return nil
    }

    /// Total de suscripciones al mes, convertido a quetzales.
    var subscriptionsMonthlyQ: Double {
        data.subscriptions.reduce(0) { $0 + $1.inQuetzales(rate: data.usdRate) }
    }

    /// Total solo de las suscripciones en dólares.
    var subscriptionsMonthlyUSD: Double {
        data.subscriptions.filter { $0.currency == .usd }.reduce(0) { $0 + $1.amount }
    }

    func setUSDRate(_ rate: Double) {
        guard rate > 0 else { return }
        data.usdRate = rate
    }

    func addSubscription(name: String, amount: Double, day: Int, currency: Currency = .gtq) {
        data.subscriptions.append(Subscription(name: name, day: day, amount: amount, currency: currency))
        NotificationService.shared.scheduleReminders(for: data.subscriptions)
        let next = Calendar.current.nextPayment(day: day)
        flash("\(name) agregada. Pago el \(DateText.dayAndMonth(next)).")
    }

    func removeSubscription(_ sub: Subscription) {
        data.subscriptions.removeAll { $0.id == sub.id }
        NotificationService.shared.scheduleReminders(for: data.subscriptions)
    }

    func removeMovement(_ m: Movement) {
        guard let i = data.movements.firstIndex(of: m) else { return }
        if m.isTransfer {
            data.savings += m.amount
            data.checking -= m.amount
        } else if m.account == .monetaria {
            data.checking -= m.amount
        } else {
            data.savings -= m.amount
        }
        data.movements.remove(at: i)
    }

    /// Exporta los movimientos del mes a un CSV (se abre directo en Excel/Numbers).
    func exportExpensesCSV() -> URL {
        let month = DateText.monthTitle(.now).lowercased().replacingOccurrences(of: " ", with: "-")
        let url = FileManager.default.temporaryDirectory.appending(path: "gastos-\(month).csv")
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd HH:mm"
        var rows = ["Fecha,Descripción,Categoría,Detalle,Monto (Q)"]
        for m in data.movements.sorted(by: { $0.date < $1.date }) {
            let cells = [f.string(from: m.date), m.name, m.isTransfer ? "Transferencia" : m.category.rawValue, m.detail, String(format: "%.2f", m.amount)]
            rows.append(cells.map { "\"\($0.replacingOccurrences(of: "\"", with: "\"\""))\"" }.joined(separator: ","))
        }
        rows.append("")
        rows.append("\"Total ingresos\",,,,\(String(format: "%.2f", monthIncome))")
        rows.append("\"Total gastos\",,,,\(String(format: "%.2f", -monthExpenses))")
        // BOM para que Excel lea bien las tildes.
        try? ("\u{FEFF}" + rows.joined(separator: "\n")).write(to: url, atomically: true, encoding: .utf8)
        return url
    }

    /// Pone los saldos reales de las cuentas.
    func setBalances(savings: Double, checking: Double, cardLast4: String) {
        data.savings = savings
        data.checking = checking
        data.cardLast4 = String(cardLast4.filter(\.isNumber).suffix(4))
        flash("Saldos actualizados.")
    }

    var cardLabel: String { data.cardLast4.isEmpty ? "Tarjeta" : "Tarjeta •••• \(data.cardLast4)" }

    // MARK: - Ajustes

    /// Cambia el nombre del dueño (también en su ficha de Face ID).
    func renameOwner(_ name: String) {
        data.ownerName = name
        if let i = data.people.firstIndex(where: { $0.role == .owner }) {
            data.people[i].name = name
        }
    }

    /// Borra todo (rostros, fotos, entradas, movimientos) y deja la app como nueva.
    func eraseAllData() {
        var fresh = AppData()
        fresh.ownerName = data.ownerName
        fresh.macName = data.macName
        fresh.people = [Person(name: data.ownerName, relation: "Dueño", role: .owner, palette: .blue)]
        data = fresh
        showBanner = false
        showIntruderAlert = false
        welcomeName = nil
        NotificationService.shared.scheduleReminders(for: [])
        flash("Se borraron todos los datos.")
    }
}

enum AppTab: Hashable {
    case home, faceID, days, bank
}
