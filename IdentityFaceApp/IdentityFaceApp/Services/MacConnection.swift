import Foundation

/// Lo que el iPhone le puede pedir a la Mac.
///
/// Hoy la app usa `SimulatedMacConnection`. Cuando exista el agente de macOS
/// (la app que corre en la Mac al iniciar sesión) se crea otra implementación
/// —por ejemplo con CloudKit o un servidor propio— sin tocar las pantallas.
protocol MacConnection: AnyObject {
    var macName: String { get }
    var isOnline: Bool { get }

    func setLocked(_ part: MacPart, locked: Bool) async throws
    func lockEntireMac() async throws
    func unlock() async throws
    func show(message: String) async throws
    func takePhoto() async throws -> CapturedPhoto
    func fetchActivity() async throws -> MacActivity
}

/// Mac de mentira para probar toda la app sin el agente de macOS.
final class SimulatedMacConnection: MacConnection {
    let macName: String
    private(set) var isOnline = true
    private var activity: MacActivity

    init(macName: String = "MacBook Pro de Javier") {
        self.macName = macName
        self.activity = MacActivity(
            activeApp: "Xcode",
            activeWindow: "IdentityFaceApp.swift",
            usage: [
                AppUsage(name: "Xcode", minutes: 190, palette: .blue),
                AppUsage(name: "Safari", minutes: 65, palette: .cyan),
                AppUsage(name: "WhatsApp", minutes: 25, palette: .green),
                AppUsage(name: "Excel", minutes: 18, palette: .green),
            ],
            updatedAt: .now
        )
    }

    func setLocked(_ part: MacPart, locked: Bool) async throws { try await latency() }
    func lockEntireMac() async throws { try await latency() }
    func unlock() async throws { try await latency() }
    func show(message: String) async throws { try await latency() }

    func takePhoto() async throws -> CapturedPhoto {
        try await latency(0.6)
        return CapturedPhoto(date: .now, subject: .owner, personName: "Javier")
    }

    func fetchActivity() async throws -> MacActivity {
        try await latency()
        // La app activa va cambiando para que se vea "en vivo".
        let windows: [(String, String)] = [
            ("Xcode", "IdentityFaceApp.swift"),
            ("Safari", "developer.apple.com"),
            ("WhatsApp", "Chats"),
            ("Excel", "gastos-noviembre.xlsx"),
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
