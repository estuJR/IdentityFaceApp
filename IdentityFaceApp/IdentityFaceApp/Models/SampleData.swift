import Foundation

/// Datos de ejemplo (los mismos del prototipo) para que la app no arranque vacía.
/// Todos los nombres y montos son de ejemplo.
enum SampleData {
    static func make(now: Date = .now) -> AppData {
        let cal = Calendar.current
        func ago(days: Int, hour: Int, minute: Int = 0) -> Date {
            let day = cal.date(byAdding: .day, value: -days, to: now)!
            return cal.date(bySettingHour: hour, minute: minute, second: 0, of: day)!
        }

        var d = AppData()

        let owner = Person(name: "Javier", relation: "Dueño", role: .owner, palette: .blue, samplePhotoCount: 8)
        let mama = Person(name: "Mamá", relation: "Familia", role: .family, palette: .orange, samplePhotoCount: 6)
        let papa = Person(name: "Papá", relation: "Familia", role: .family, palette: .cyan, samplePhotoCount: 5)
        let sofia = Person(name: "Sofía", relation: "Hermana", role: .family, palette: .pink, samplePhotoCount: 4)
        d.people = [owner, mama, papa, sofia]

        let intruderPhoto = CapturedPhoto(date: ago(days: 8, hour: 21, minute: 12), subject: .unknown)
        d.photos = [intruderPhoto]
        d.entries = [
            LoginEntry(date: ago(days: 0, hour: 7, minute: 52), title: "Javier entró", kind: .recognized),
            LoginEntry(date: ago(days: 8, hour: 21, minute: 12), title: "Rostro desconocido", kind: .rejected, photoID: intruderPhoto.id),
            LoginEntry(date: ago(days: 9, hour: 19, minute: 40), title: "Mamá entró", kind: .family),
        ]

        d.activity = MacActivity(
            activeApp: "Xcode",
            activeWindow: "IdentityFaceApp.swift",
            usage: [
                AppUsage(name: "Xcode", minutes: 190, palette: .blue),
                AppUsage(name: "Safari", minutes: 65, palette: .cyan),
                AppUsage(name: "WhatsApp", minutes: 25, palette: .green),
                AppUsage(name: "Excel", minutes: 18, palette: .green),
            ],
            updatedAt: now
        )

        // Horas de uso por día del mes actual (patrón del prototipo).
        let pattern: [Double] = [0, 6.5, 7, 5, 8, 4, 2, 0, 7.5, 6, 8, 5.5, 7, 3, 1, 6, 7, 8.5, 6, 4, 2, 0, 5, 7, 6.5, 8, 4.2, 6, 3, 5, 2]
        let today = cal.component(.day, from: now)
        for offset in 0..<today {
            let date = cal.date(byAdding: .day, value: -offset, to: now)!
            let day = cal.component(.day, from: date)
            let hours = offset == 0 ? 4.97 : pattern[(day - 1) % pattern.count]
            guard hours > 0 else { continue }
            let first = cal.date(bySettingHour: 7, minute: 40 + (day % 20), second: 0, of: date)
            let sleep = cal.date(bySettingHour: 18 + (day % 4), minute: 45, second: 0, of: date)
            let minutes = hours * 60
            d.usageByDay[DateText.dayKey(date)] = DayUsage(
                hours: hours,
                firstLogin: first,
                sleep: offset == 0 ? nil : sleep,
                topApps: [
                    AppUsage(name: "Xcode", minutes: Int(minutes * 0.45), palette: .blue),
                    AppUsage(name: "Safari", minutes: Int(minutes * 0.2), palette: .cyan),
                    AppUsage(name: "WhatsApp", minutes: Int(minutes * 0.1), palette: .green),
                ]
            )
        }

        d.movements = [
            Movement(name: "Supermercado La Torre", category: .comida, date: ago(days: 0, hour: 12, minute: 10), detail: "Apple Pay", amount: -312.40),
            Movement(name: "Pago cliente · sitio web", category: .ingreso, date: ago(days: 1, hour: 10), detail: "Depósito", amount: 2500),
            Movement(name: "Uber", category: .transporte, date: ago(days: 1, hour: 19, minute: 5), detail: "Apple Pay", amount: -42),
            Movement(name: "Cinépolis", category: .entretenimiento, date: ago(days: 3, hour: 20), detail: "Apple Pay", amount: -95),
            Movement(name: "Pollo Campero", category: .comida, date: ago(days: 4, hour: 13, minute: 30), detail: "Apple Pay", amount: -68.50),
            Movement(name: "Amazon", category: .compras, date: ago(days: 5, hour: 9), detail: "Tarjeta •••• 4417", amount: -429.75),
            Movement(name: "Gasolina Puma", category: .transporte, date: ago(days: 6, hour: 8), detail: "Apple Pay", amount: -378),
            Movement(name: "Spotify", category: .suscripciones, date: ago(days: 7, hour: 6), detail: "Suscripción", amount: -39),
            Movement(name: "Netflix", category: .suscripciones, date: ago(days: 9, hour: 6), detail: "Suscripción", amount: -85),
            Movement(name: "Restaurante", category: .comida, date: ago(days: 10, hour: 20), detail: "Apple Pay", amount: -559.10),
            Movement(name: "Concierto", category: .entretenimiento, date: ago(days: 12, hour: 18), detail: "Tarjeta •••• 4417", amount: -215),
            Movement(name: "Gimnasio", category: .suscripciones, date: ago(days: 14, hour: 7), detail: "Suscripción", amount: -138),
            Movement(name: "iCloud+", category: .suscripciones, date: ago(days: 16, hour: 6), detail: "Suscripción", amount: -23),
            Movement(name: "Salario", category: .ingreso, date: ago(days: max(0, today - 1), hour: 8), detail: "Depósito", amount: 4000),
        ]

        d.subscriptions = [
            Subscription(name: "Gimnasio", day: 1, amount: 138),
            Subscription(name: "Netflix", day: 8, amount: 85),
            Subscription(name: "Spotify", day: 15, amount: 39),
            Subscription(name: "iCloud+", day: 28, amount: 23),
        ]
        return d
    }
}
