import Foundation

enum Money {
    private static let formatter: NumberFormatter = {
        let f = NumberFormatter()
        f.locale = Locale(identifier: "es_GT")
        f.numberStyle = .decimal
        f.minimumFractionDigits = 2
        f.maximumFractionDigits = 2
        return f
    }()

    /// "Q 1,234.50"
    static func format(_ value: Double) -> String {
        "Q " + (formatter.string(from: NSNumber(value: value)) ?? String(format: "%.2f", value))
    }

    /// "$15.99"
    static func formatUSD(_ value: Double) -> String {
        "$" + (formatter.string(from: NSNumber(value: value)) ?? String(format: "%.2f", value))
    }

    static func format(_ value: Double, in currency: Currency) -> String {
        currency == .usd ? formatUSD(value) : format(value)
    }

    /// "+Q 25.00" / "−Q 25.00"
    static func signed(_ value: Double) -> String {
        (value >= 0 ? "+" : "−") + format(abs(value))
    }

    /// Lee "Q 45.00", "45", "1,200.5"…
    static func parse(_ text: String) -> Double? {
        let cleaned = text.filter { $0.isNumber || $0 == "." }
        guard let v = Double(cleaned), v > 0 else { return nil }
        return v
    }

    /// Busca el monto dentro de un texto, por ejemplo un SMS del banco:
    /// "Compra aprobada por Q1,234.50 en SUPER LA TORRE" → 1234.50.
    /// Prefiere números con "Q", "GTQ" o "monto" al lado.
    static func amount(in text: String) -> Double? {
        let patterns = [
            #"(?:GTQ|Q)\.?\s?([0-9]{1,3}(?:,[0-9]{3})*(?:\.[0-9]{1,2})?|[0-9]+(?:\.[0-9]{1,2})?)"#,
            #"(?i)monto[^0-9]{0,10}([0-9]{1,3}(?:,[0-9]{3})*(?:\.[0-9]{1,2})?|[0-9]+(?:\.[0-9]{1,2})?)"#,
            #"([0-9]{1,3}(?:,[0-9]{3})*\.[0-9]{2}|[0-9]+\.[0-9]{2})"#,
        ]
        for pattern in patterns {
            guard let regex = try? NSRegularExpression(pattern: pattern),
                  let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
                  let range = Range(match.range(at: 1), in: text),
                  let value = Double(text[range].replacingOccurrences(of: ",", with: "")), value > 0
            else { continue }
            return value
        }
        return nil
    }
}

enum DateText {
    static let spanish = Locale(identifier: "es_GT")

    private static func make(_ format: String) -> DateFormatter {
        let f = DateFormatter()
        f.locale = spanish
        f.dateFormat = format
        return f
    }

    private static let longDay = make("EEEE d 'de' MMMM")
    private static let time = make("h:mm a")
    private static let shortDay = make("d MMM")
    private static let monthYear = make("MMMM yyyy")
    private static let dayMonth = make("d 'de' MMMM")
    private static let key = make("yyyy-MM-dd")

    /// "Viernes 27 de noviembre"
    static func headerDay(_ date: Date = .now) -> String { longDay.string(from: date).capitalizedFirst }

    /// "Noviembre 2026"
    static func monthTitle(_ date: Date) -> String { monthYear.string(from: date).capitalizedFirst }

    /// "27 de noviembre"
    static func dayAndMonth(_ date: Date) -> String { dayMonth.string(from: date) }

    /// "1:33 p.m."
    static func clock(_ date: Date) -> String { time.string(from: date) }

    /// "Hoy, 1:33 p.m." / "Ayer, 9:00 a.m." / "19 nov, 9:12 p.m."
    static func relative(_ date: Date) -> String {
        let cal = Calendar.current
        let prefix: String
        if cal.isDateInToday(date) { prefix = "Hoy" }
        else if cal.isDateInYesterday(date) { prefix = "Ayer" }
        else { prefix = shortDay.string(from: date).replacingOccurrences(of: ".", with: "") }
        return "\(prefix), \(clock(date))"
    }

    /// "Hoy" / "Ayer" / "24 nov"
    static func shortRelative(_ date: Date) -> String {
        let cal = Calendar.current
        if cal.isDateInToday(date) { return "Hoy" }
        if cal.isDateInYesterday(date) { return "Ayer" }
        return shortDay.string(from: date).replacingOccurrences(of: ".", with: "")
    }

    /// Clave de día "2026-11-27".
    static func dayKey(_ date: Date) -> String { key.string(from: date) }
}

extension String {
    var capitalizedFirst: String { prefix(1).uppercased() + dropFirst() }
    var nilIfEmpty: String? { isEmpty ? nil : self }
}

extension Calendar {
    /// Próxima fecha de cobro para un día del mes (1 a 30), a partir de hoy.
    func nextPayment(day: Int, from now: Date = .now) -> Date {
        let today = startOfDay(for: now)
        var comps = dateComponents([.year, .month], from: today)
        for _ in 0..<3 {
            let range = self.range(of: .day, in: .month, for: date(from: comps)!)!
            comps.day = min(day, range.count)
            if let d = date(from: comps), d >= today { return d }
            comps.day = nil
            comps.month! += 1
        }
        return today
    }

    func daysUntil(_ date: Date, from now: Date = .now) -> Int {
        dateComponents([.day], from: startOfDay(for: now), to: startOfDay(for: date)).day ?? 0
    }
}
