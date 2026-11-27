import Foundation
import Observation
import UIKit

/// Todo lo que la app guarda en el iPhone.
struct AppData: Codable {
    var ownerName = "Javier"
    var macName = "MacBook Pro de Javier"

    var macStatus: MacStatus = .protected
    var lockedParts: Set<MacPart> = []
    var currentMessage: MacMessage?
    var messages: [MacMessage] = []

    var people: [Person] = []
    var entries: [LoginEntry] = []
    var photos: [CapturedPhoto] = []
    var pendingPhotoID: UUID?

    var activity = MacActivity(activeApp: "Xcode", activeWindow: "IdentityFaceApp.swift", usage: [], updatedAt: .now)
    var usageByDay: [String: DayUsage] = [:]

    var savings: Double = 8450
    var checking: Double = 3120.50
    var cardLast4 = "4417"
    var movements: [Movement] = []
    var subscriptions: [Subscription] = []

    var matchThreshold: Double = Double(FaceAnalyzer.defaultThreshold)
}

/// A quién simular cuando "alguien pone la contraseña" en la Mac.
enum Visitor: Hashable {
    case person(Person)
    case stranger
    case image(UIImage)
}

@Observable
final class AppStore {
    // MARK: Estado guardado
    var data: AppData { didSet { save() } }

    // MARK: Estado de la interfaz (no se guarda)
    var selectedTab: AppTab = .home
    var showIntruderAlert = false
    var showBanner = false
    var showMacSimulator = false
    var toast: String?
    /// Nombre que aparece en la Mac como "Bienvenido, …".
    var welcomeName: String?
    var isBusy = false

    let mac: MacConnection
    private let fileURL: URL
    private var toastTask: Task<Void, Never>?

    init(mac: MacConnection = SimulatedMacConnection(), inMemory: Bool = false) {
        self.mac = mac
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        fileURL = dir.appending(path: "identity-faceapp.json")

        if !inMemory, let raw = try? Data(contentsOf: fileURL), let saved = try? JSONDecoder().decode(AppData.self, from: raw) {
            data = saved
        } else {
            data = SampleData.make()
        }

        NotificationService.shared.onDecision = { [weak self] id, accept in
            guard let self, self.data.pendingPhotoID == id else { return }
            self.decide(accept: accept)
        }
        NotificationService.shared.onOpenAlert = { [weak self] in
            guard let self, self.data.pendingPhotoID != nil else { return }
            self.showBanner = false
            self.showIntruderAlert = true
        }
    }

    private func save() {
        guard let raw = try? JSONEncoder().encode(data) else { return }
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
        switch data.macStatus {
        case .scanning: "Verificando rostro…"
        case .locked: data.pendingPhotoID != nil ? "Bloqueada · esperando tu decisión" : "Bloqueada por ti"
        case .protected: anyPartLocked ? "En línea · bloqueo parcial activo" : "Protegida · en línea"
        }
    }

    // MARK: - Bloquear

    func toggle(_ part: MacPart) {
        let locked = !data.lockedParts.contains(part)
        if locked { data.lockedParts.insert(part) } else { data.lockedParts.remove(part) }
        Task { try? await mac.setLocked(part, locked: locked) }
    }

    func lockEntireMac() {
        data.macStatus = .locked
        Task { try? await mac.lockEntireMac() }
        flash("Mac bloqueada por completo.")
    }

    func unlockMac() {
        if data.pendingPhotoID != nil { decide(accept: true); return }
        data.macStatus = .protected
        Task { try? await mac.unlock() }
        flash("Mac desbloqueada.")
    }

    // MARK: - Mensaje

    func send(message: String) {
        let text = message.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { flash("Escribe un mensaje primero."); return }
        let msg = MacMessage(date: .now, text: text)
        data.currentMessage = msg
        data.messages.insert(msg, at: 0)
        Task { try? await mac.show(message: text) }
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
            flash("No se pudo tomar la foto.")
        }
    }

    func deletePhoto(_ photo: CapturedPhoto) {
        guard let i = data.photos.firstIndex(of: photo) else { return }
        data.photos[i].inTrash = true
    }

    // MARK: - Actividad

    func refreshActivity() async {
        if let activity = try? await mac.fetchActivity() {
            data.activity = activity
            var today = data.usageByDay[DateText.dayKey(.now)] ?? DayUsage(hours: 0, firstLogin: nil, sleep: nil, topApps: [])
            today.topApps = activity.usage
            today.hours = Double(activity.totalMinutes) / 60
            data.usageByDay[DateText.dayKey(.now)] = today
        }
    }

    // MARK: - Face ID

    func addPerson(name: String, relation: String, images: [UIImage]) async throws {
        var prints: [Data] = []
        var thumb: Data?
        for image in images {
            let sample = try await FaceAnalyzer.analyze(image)
            prints.append(sample.featurePrint)
            if thumb == nil { thumb = sample.thumbnail }
        }
        let palettes: [Palette] = [.green, .orange, .cyan, .pink, .amber]
        let person = Person(
            name: name, relation: relation, role: .family,
            palette: palettes[family.count % palettes.count],
            thumbnail: thumb, featurePrints: prints
        )
        data.people.append(person)
        flash("\(name) ahora puede entrar a tu Mac.")
    }

    /// Agrega más fotos al dueño o a un familiar para mejorar el reconocimiento.
    func addPhotos(to person: Person, images: [UIImage]) async throws {
        guard let i = data.people.firstIndex(where: { $0.id == person.id }) else { return }
        for image in images {
            let sample = try await FaceAnalyzer.analyze(image)
            data.people[i].featurePrints.append(sample.featurePrint)
            if data.people[i].thumbnail == nil { data.people[i].thumbnail = sample.thumbnail }
        }
        flash("Rostro de \(person.name) actualizado.")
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
            NotificationService.shared.notifyIntruder(photoID: photo.id, macName: data.macName)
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
            Task { try? await mac.unlock() }
            flash("Mac liberada. La foto se envió a la papelera.")
        } else {
            data.macStatus = .locked
            flash("La Mac sigue bloqueada. La foto quedó guardada.")
        }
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

    func addExpense(amount: Double, description: String, category: Category) {
        data.checking -= amount
        data.movements.insert(Movement(name: description, category: category, date: .now, detail: "Tarjeta •••• \(data.cardLast4)", amount: -amount), at: 0)
        flash("Gasto de \(Money.format(amount)) guardado.")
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

    func addSubscription(name: String, amount: Double, day: Int) {
        data.subscriptions.append(Subscription(name: name, day: day, amount: amount))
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

    // MARK: - Ajustes

    func resetDemoData() {
        data = SampleData.make()
        showBanner = false
        showIntruderAlert = false
        welcomeName = nil
        flash("Datos de ejemplo restaurados.")
    }
}

enum AppTab: Hashable {
    case home, faceID, days, bank
}
