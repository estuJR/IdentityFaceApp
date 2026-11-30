import AppKit

/// Lleva la cuenta de qué app está al frente y cuánto tiempo se usa cada una por día.
final class ActivityTracker {
    /// día ("2026-11-30") → app → segundos
    private var usage: [String: [String: Double]] = [:]
    private var currentApp: String?
    private var since = Date()
    private var timer: Timer?
    private let defaultsKey = "activity-usage"

    func start() {
        if let raw = UserDefaults.standard.data(forKey: defaultsKey),
           let saved = try? JSONDecoder().decode([String: [String: Double]].self, from: raw) {
            usage = saved
        }
        currentApp = NSWorkspace.shared.frontmostApplication?.localizedName
        since = .now
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] note in
            let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            MainActor.assumeIsolated {
                self?.flush()
                self?.currentApp = app?.localizedName
            }
        }
        timer = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.flush() }
        }
    }

    /// Suma el tiempo de la app actual y guarda.
    func flush() {
        let now = Date()
        if let app = currentApp, app != "FaceApp Mac", app != "IdentityFaceMac" {
            let key = Self.dayKey(now)
            usage[key, default: [:]][app, default: 0] += now.timeIntervalSince(since)
        }
        since = now
        // Solo se guardan los últimos 40 días.
        if usage.count > 40 {
            for key in usage.keys.sorted().dropLast(40) { usage[key] = nil }
        }
        if let raw = try? JSONEncoder().encode(usage) {
            UserDefaults.standard.set(raw, forKey: defaultsKey)
        }
    }

    func report() -> ActivityReport {
        flush()
        let front = NSWorkspace.shared.frontmostApplication
        let today = usage[Self.dayKey(.now)] ?? [:]
        let apps = today
            .map { AppMinutes(name: $0.key, minutes: Int($0.value / 60)) }
            .filter { $0.minutes > 0 }
            .sorted { $0.minutes > $1.minutes }
        return ActivityReport(
            activeApp: front?.localizedName ?? "—",
            activeWindow: front.flatMap { Self.windowTitle(pid: $0.processIdentifier) } ?? "",
            usage: Array(apps.prefix(8)),
            updatedAt: .now
        )
    }

    /// Título de la ventana al frente. macOS solo lo da si FaceApp tiene permiso de "Grabación de pantalla".
    private static func windowTitle(pid: pid_t) -> String? {
        guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else { return nil }
        for window in list {
            guard (window[kCGWindowOwnerPID as String] as? pid_t) == pid,
                  (window[kCGWindowLayer as String] as? Int) == 0
            else { continue }
            if let name = window[kCGWindowName as String] as? String, !name.isEmpty { return name }
        }
        return nil
    }

    static func dayKey(_ date: Date) -> String {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        return f.string(from: date)
    }
}
