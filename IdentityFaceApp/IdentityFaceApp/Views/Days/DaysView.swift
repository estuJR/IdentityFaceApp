import SwiftUI

/// Actividad de la Mac por día: calendario del mes y línea de tiempo del día elegido.
struct DaysView: View {
    @Environment(AppStore.self) private var store
    @State private var month = Calendar.current.dateInterval(of: .month, for: .now)!.start
    @State private var selected = Calendar.current.startOfDay(for: .now)

    private let cal = Calendar.current
    private let weekdays = ["D", "L", "M", "M", "J", "V", "S"]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 0) {
                    ScreenHeader(caption: "Actividad por día", title: "Days")

                    VStack(spacing: 10) {
                        HStack {
                            Button { shiftMonth(-1) } label: { Image(systemName: "chevron.left") }
                            Text(DateText.monthTitle(month)).font(.headline)
                            Button { shiftMonth(1) } label: { Image(systemName: "chevron.right") }
                                .disabled(cal.isDate(month, equalTo: .now, toGranularity: .month))
                            Spacer()
                            Text("\(Int(monthHours.rounded())) h de uso")
                                .font(.footnote).foregroundStyle(Color.appMuted)
                        }

                        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 7), spacing: 6) {
                            ForEach(Array(weekdays.enumerated()), id: \.offset) { _, w in
                                Text(w).font(.caption2.bold()).foregroundStyle(Color.appMuted)
                            }
                            ForEach(0..<leadingBlanks, id: \.self) { _ in Color.clear.frame(height: 40) }
                            ForEach(daysInMonth, id: \.self) { day in
                                DayCell(
                                    day: cal.component(.day, from: day),
                                    color: dotColor(for: day),
                                    isSelected: cal.isDate(day, inSameDayAs: selected),
                                    isFuture: day > .now
                                ) { selected = day }
                            }
                        }

                        HStack(spacing: 14) {
                            Legend(color: .appGreen, text: "+6 h")
                            Legend(color: Color(hex: 0x2F7D4A), text: "Poco uso")
                            Legend(color: .appRed, text: "Intruso")
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .card()

                    SectionHeader("\(DateText.dayAndMonth(selected)) · \(hoursText(for: selected))")
                    Timeline(events: events(for: selected))

                    if let usage = store.data.usageByDay[DateText.dayKey(selected)], !usage.topApps.isEmpty {
                        SectionHeader("Apps más usadas")
                        let maxM = Double(usage.topApps.map(\.minutes).max() ?? 1)
                        VStack(spacing: 12) {
                            ForEach(usage.topApps) { app in
                                VStack(spacing: 6) {
                                    HStack {
                                        Text(app.name)
                                        Spacer()
                                        Text(ActivityView.duration(app.minutes)).foregroundStyle(Color.appMuted)
                                    }
                                    .font(.subheadline)
                                    ProgressBar(fraction: Double(app.minutes) / maxM, color: app.palette.color)
                                }
                            }
                        }
                        .card()
                    }
                }
                .padding(.horizontal, 18)
                .padding(.bottom, 24)
            }
            .background(Color.appBackground)
            .toolbar(.hidden, for: .navigationBar)
        }
    }

    // MARK: - Datos

    private var daysInMonth: [Date] {
        let range = cal.range(of: .day, in: .month, for: month)!
        return range.compactMap { cal.date(byAdding: .day, value: $0 - 1, to: month) }
    }

    private var leadingBlanks: Int { cal.component(.weekday, from: month) - 1 }

    private var monthHours: Double {
        daysInMonth.reduce(0) { $0 + (store.data.usageByDay[DateText.dayKey($1)]?.hours ?? 0) }
    }

    private func entries(on day: Date) -> [LoginEntry] {
        store.data.entries.filter { cal.isDate($0.date, inSameDayAs: day) }
    }

    private func dotColor(for day: Date) -> Color {
        if day > .now { return .clear }
        if entries(on: day).contains(where: { $0.kind.isBad }) { return .appRed }
        let h = store.data.usageByDay[DateText.dayKey(day)]?.hours ?? 0
        if h > 6 { return .appGreen }
        if h > 0 { return Color(hex: 0x2F7D4A) }
        return .clear
    }

    private func hoursText(for day: Date) -> String {
        let h = store.data.usageByDay[DateText.dayKey(day)]?.hours ?? 0
        return h == 0 ? "sin uso" : String(format: "%.1f h", h)
    }

    private func events(for day: Date) -> [TimelineEvent] {
        var list: [TimelineEvent] = []
        let usage = store.data.usageByDay[DateText.dayKey(day)]
        let dayEntries = entries(on: day)
        // Si ya hay una entrada real del dueño ese día, no se repite el inicio de sesión.
        if let first = usage?.firstLogin, !dayEntries.contains(where: { $0.kind == .recognized }) {
            list.append(TimelineEvent(date: first, text: "Inicio de sesión · \(store.data.ownerName) reconocido", tone: .good))
        }
        if let usage {
            var t = usage.firstLogin ?? day
            for app in usage.topApps.prefix(2) {
                t = t.addingTimeInterval(20 * 60)
                list.append(TimelineEvent(date: t, text: "\(app.name) · \(ActivityView.duration(app.minutes))", tone: .neutral))
                t = t.addingTimeInterval(Double(app.minutes) * 60)
            }
        }
        for e in dayEntries {
            let text: String
            switch e.kind {
            case .rejected: text = "Rostro desconocido · rechazado desde el iPhone"
            case .pending: text = "Rostro desconocido · esperando tu decisión"
            case .accepted: text = "Persona desconocida · aceptada por ti"
            case .family: text = "\(e.title) · Familia"
            case .recognized: text = "Inicio de sesión · \(e.title.replacingOccurrences(of: " entró", with: "")) reconocido"
            }
            list.append(TimelineEvent(date: e.date, text: text, tone: e.kind.isBad ? .bad : .good))
        }
        if let sleep = usage?.sleep {
            list.append(TimelineEvent(date: sleep, text: "Suspensión", tone: .neutral))
        }
        if list.isEmpty {
            return [TimelineEvent(date: nil, text: "La Mac no se usó", tone: .neutral)]
        }
        return list.sorted { ($0.date ?? .distantPast) < ($1.date ?? .distantPast) }
    }

    private func shiftMonth(_ delta: Int) {
        month = cal.date(byAdding: .month, value: delta, to: month)!
        let today = cal.startOfDay(for: .now)
        selected = cal.isDate(month, equalTo: today, toGranularity: .month) ? today : month
    }
}

private struct DayCell: View {
    let day: Int
    let color: Color
    let isSelected: Bool
    let isFuture: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 3) {
                Text("\(day)").font(.system(size: 14, weight: isSelected ? .bold : .regular))
                Circle().fill(color).frame(width: 5, height: 5)
            }
            .frame(maxWidth: .infinity, minHeight: 40)
            .background(isSelected ? Color.appBlue.opacity(0.25) : .clear, in: RoundedRectangle(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(isSelected ? Color.appBlue : .clear, lineWidth: 1))
            .foregroundStyle(isFuture ? Color.appMuted.opacity(0.4) : Color.appInk)
        }
        .buttonStyle(.plain)
        .disabled(isFuture)
    }
}

private struct Legend: View {
    let color: Color
    let text: String
    var body: some View {
        HStack(spacing: 5) {
            Circle().fill(color).frame(width: 7, height: 7)
            Text(text).font(.caption2).foregroundStyle(Color.appMuted)
        }
    }
}

struct TimelineEvent: Identifiable {
    enum Tone { case good, bad, neutral }
    let id = UUID()
    let date: Date?
    let text: String
    let tone: Tone
}

private struct Timeline: View {
    let events: [TimelineEvent]

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(events.enumerated()), id: \.element.id) { i, e in
                HStack(alignment: .top, spacing: 12) {
                    VStack(spacing: 0) {
                        Circle().fill(color(e.tone)).frame(width: 10, height: 10).padding(.top, 4)
                        if i < events.count - 1 {
                            Rectangle().fill(Color.appLine).frame(width: 2).frame(maxHeight: .infinity)
                        }
                    }
                    .frame(width: 10)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(e.date.map { DateText.clock($0) } ?? "Todo el día").font(.caption).foregroundStyle(Color.appMuted)
                        Text(e.text).font(.subheadline.weight(.medium))
                    }
                    .padding(.bottom, 14)
                    Spacer(minLength: 0)
                }
            }
        }
        .card()
    }

    private func color(_ tone: TimelineEvent.Tone) -> Color {
        switch tone {
        case .good: .appGreen
        case .bad: .appRed
        case .neutral: .appMuted
        }
    }
}
