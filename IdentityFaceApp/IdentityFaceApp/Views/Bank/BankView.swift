import SwiftUI

/// Finanzas: saldo, cuentas, gastos por categoría, movimientos y suscripciones.
struct BankView: View {
    @Environment(AppStore.self) private var store

    enum Section: String, CaseIterable { case resumen = "Resumen", movimientos = "Movimientos", suscripciones = "Suscripciones" }
    enum SheetKind: String, Identifiable { case expense, income, transfer, subscription, balances; var id: String { rawValue } }

    @State private var section: Section = .resumen
    @State private var sheet: SheetKind?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 0) {
                    ScreenHeader(caption: DateText.monthTitle(.now), title: "Bank") {
                        Menu {
                            Button { sheet = .expense } label: { Label("Agregar gasto", systemImage: "minus.circle") }
                            Button { sheet = .income } label: { Label("Agregar ingreso", systemImage: "plus.circle") }
                            Divider()
                            Button { sheet = .balances } label: { Label("Ajustar saldos", systemImage: "slider.horizontal.3") }
                        } label: {
                            Image(systemName: "plus")
                                .font(.system(size: 18, weight: .semibold))
                                .foregroundStyle(.white)
                                .frame(width: 40, height: 40)
                                .background(Color.appBlue, in: Circle())
                        }
                        .accessibilityLabel("Agregar")
                    }

                    if store.data.savings == 0 && store.data.checking == 0 && store.data.movements.isEmpty {
                        Button { sheet = .balances } label: {
                            HStack(spacing: 12) {
                                IconBadge(systemName: "banknote", color: .appBlue, size: 38)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("Pon tus saldos").font(.subheadline.bold()).foregroundStyle(Color.appInk)
                                    Text("Escribe cuánto tienes en ahorros y en la monetaria para empezar.")
                                        .font(.caption).foregroundStyle(Color.appMuted)
                                }
                                Spacer()
                                Image(systemName: "chevron.right").foregroundStyle(Color.appMuted)
                            }
                            .card()
                        }
                        .buttonStyle(.plain)
                        .padding(.bottom, 10)
                    }

                    BalanceCard()

                    HStack(spacing: 10) {
                        AccountTile(title: "Cuenta de ahorros", amount: store.data.savings, footer: nil)
                        AccountTile(title: "Cuenta monetaria", amount: store.data.checking, footer: store.data.cardLast4.isEmpty ? nil : store.cardLabel)
                    }
                    .padding(.top, 10)

                    Button { sheet = .transfer } label: {
                        Label("Pasar de ahorros a monetaria", systemImage: "arrow.down.to.line")
                    }
                    .buttonStyle(.wide(.gray))
                    .padding(.vertical, 12)

                    Picker("Sección", selection: $section) {
                        ForEach(Section.allCases, id: \.self) { Text($0.rawValue) }
                    }
                    .pickerStyle(.segmented)
                    .padding(.bottom, 4)

                    switch section {
                    case .resumen: CategorySummary()
                    case .movimientos: MovementList()
                    case .suscripciones: SubscriptionList { sheet = .subscription }
                    }

                    ShareLink(item: store.exportExpensesCSV()) {
                        Label("Descargar Excel", systemImage: "square.and.arrow.down")
                            .frame(maxWidth: .infinity, minHeight: 50)
                            .background(Color.appCard2, in: RoundedRectangle(cornerRadius: 14))
                            .foregroundStyle(Color.appInk)
                            .font(.system(size: 16, weight: .semibold))
                    }
                    .padding(.top, 8)
                }
                .padding(.horizontal, 18)
                .padding(.bottom, 24)
            }
            .background(Color.appBackground)
            .toolbar(.hidden, for: .navigationBar)
            .sheet(item: $sheet) { kind in
                switch kind {
                case .expense: AddExpenseSheet()
                case .income: AddIncomeSheet()
                case .transfer: TransferSheet()
                case .subscription: AddSubscriptionSheet()
                case .balances: BalancesSheet()
                }
            }
        }
    }
}

private struct BalanceCard: View {
    @Environment(AppStore.self) private var store

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Saldo total").font(.footnote).foregroundStyle(.white.opacity(0.8))
            Text(Money.format(store.totalBalance))
                .font(.system(size: 34, weight: .bold))
                .contentTransition(.numericText())
                .monospacedDigit()
            HStack {
                VStack(alignment: .leading) {
                    Text("Ingresos").font(.caption).foregroundStyle(.white.opacity(0.75))
                    Text("+" + Money.format(store.monthIncome)).font(.subheadline.bold())
                }
                Spacer()
                VStack(alignment: .leading) {
                    Text("Gastos").font(.caption).foregroundStyle(.white.opacity(0.75))
                    Text("−" + Money.format(store.monthExpenses)).font(.subheadline.bold())
                }
                Spacer()
            }
            .padding(.top, 6)
        }
        .foregroundStyle(.white)
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            LinearGradient(colors: [Color(hex: 0x2E5BD8), Color(hex: 0x4F8CFF), Color(hex: 0x6A5CFF)], startPoint: .topLeading, endPoint: .bottomTrailing),
            in: RoundedRectangle(cornerRadius: 22, style: .continuous)
        )
        .animation(.default, value: store.totalBalance)
    }
}

private struct AccountTile: View {
    let title: String
    let amount: Double
    let footer: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.caption).foregroundStyle(Color.appMuted)
            Text(Money.format(amount)).font(.system(size: 17, weight: .semibold)).monospacedDigit()
                .minimumScaleFactor(0.7).lineLimit(1)
            if let footer { Text(footer).font(.caption2).foregroundStyle(Color.appMuted) }
        }
        .frame(maxHeight: .infinity, alignment: .topLeading)
        .card()
    }
}

private struct CategorySummary: View {
    @Environment(AppStore.self) private var store

    var body: some View {
        let cats = store.expensesByCategory
        let maxV = cats.map(\.1).max() ?? 1
        SectionHeader("Gastos por categoría")
        VStack(spacing: 12) {
            if cats.isEmpty {
                Text("Sin gastos este mes.").font(.subheadline).foregroundStyle(Color.appMuted)
            }
            ForEach(cats, id: \.0) { cat, value in
                VStack(spacing: 6) {
                    HStack {
                        Text(cat.rawValue)
                        Spacer()
                        Text(Money.format(value)).fontWeight(.semibold).monospacedDigit()
                    }
                    .font(.subheadline)
                    ProgressBar(fraction: value / maxV, color: cat.palette.color)
                }
            }
        }
        .card()
    }
}

private struct MovementList: View {
    @Environment(AppStore.self) private var store

    var body: some View {
        let list = store.data.movements.sorted { $0.date > $1.date }
        VStack(spacing: 0) {
            if list.isEmpty {
                Text("Todavía no hay movimientos. Agrega un gasto o ingreso con el botón +.")
                    .font(.subheadline).foregroundStyle(Color.appMuted).padding(.vertical, 12)
            }
            ForEach(Array(list.enumerated()), id: \.element.id) { i, m in
                if i > 0 { RowDivider() }
                HStack(spacing: 12) {
                    Text(String(m.category.rawValue.prefix(1)))
                        .font(.subheadline.bold())
                        .foregroundStyle(m.category.palette.color)
                        .frame(width: 34, height: 34)
                        .background(m.category.palette.color.opacity(0.15), in: Circle())
                    VStack(alignment: .leading, spacing: 2) {
                        Text(m.name).font(.subheadline).lineLimit(1)
                        Text("\(m.isTransfer ? "Transferencia" : m.category.rawValue) · \(DateText.shortRelative(m.date)) · \(m.detail)")
                            .font(.caption).foregroundStyle(Color.appMuted).lineLimit(1)
                    }
                    Spacer()
                    Text(Money.signed(m.amount))
                        .font(.subheadline.weight(.semibold))
                        .monospacedDigit()
                        .foregroundStyle(m.amount > 0 ? Color.appGreen : Color.appInk)
                }
                .padding(.vertical, 11)
                .contextMenu {
                    Button("Eliminar", systemImage: "trash", role: .destructive) { store.removeMovement(m) }
                }
            }
        }
        .card()
        .padding(.top, 8)
    }
}

private struct SubscriptionList: View {
    @Environment(AppStore.self) private var store
    var onAdd: () -> Void

    var body: some View {
        let cal = Calendar.current
        VStack(spacing: 0) {
            ForEach(store.subscriptionsByNextPayment) { sub in
                let next = cal.nextPayment(day: sub.day)
                let left = cal.daysUntil(next)
                HStack(spacing: 12) {
                    Text(String(sub.name.prefix(1)))
                        .font(.subheadline.bold())
                        .foregroundStyle(Color.appBlue)
                        .frame(width: 34, height: 34)
                        .background(Color.appBlue.opacity(0.15), in: Circle())
                    VStack(alignment: .leading, spacing: 2) {
                        Text(sub.name).font(.subheadline)
                        Text("Pagar el \(DateText.dayAndMonth(next)) · \(left == 0 ? "hoy" : left == 1 ? "mañana" : "en \(left) días")")
                            .font(.caption).foregroundStyle(Color.appMuted)
                    }
                    Spacer()
                    VStack(alignment: .trailing, spacing: 3) {
                        Text(sub.formatted).font(.subheadline.weight(.semibold)).monospacedDigit()
                        if sub.currency == .usd {
                            Text("≈ \(Money.format(sub.inQuetzales(rate: store.data.usdRate)))")
                                .font(.caption2).foregroundStyle(Color.appMuted).monospacedDigit()
                        }
                        if left <= 3 { Pill(text: "Pronto", style: .bad) }
                    }
                }
                .padding(.vertical, 11)
                .contextMenu {
                    Button("Eliminar", systemImage: "trash", role: .destructive) { store.removeSubscription(sub) }
                }
                RowDivider()
            }
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Total al mes").font(.subheadline.bold())
                    Text(store.subscriptionsMonthlyUSD > 0
                         ? "Incluye \(Money.formatUSD(store.subscriptionsMonthlyUSD)) en dólares · $1 = \(Money.format(store.data.usdRate))"
                         : "Se cobran de tu tarjeta")
                        .font(.caption).foregroundStyle(Color.appMuted)
                }
                Spacer()
                Text(Money.format(store.subscriptionsMonthlyQ))
                    .font(.subheadline.weight(.semibold)).monospacedDigit()
            }
            .padding(.vertical, 11)
        }
        .card()
        .padding(.top, 8)

        Button(action: onAdd) {
            Label("Agregar suscripción", systemImage: "plus")
        }
        .buttonStyle(.wide(.blue))
        .padding(.top, 4)
    }
}

// MARK: - Hojas

struct AddExpenseSheet: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var amount = ""
    @State private var detail = ""
    @State private var category: Category = .comida
    @State private var error: String?

    var body: some View {
        NavigationStack {
            Form {
                TextField("Monto (Q)", text: $amount).keyboardType(.decimalPad)
                TextField("Descripción", text: $detail)
                Picker("Categoría", selection: $category) {
                    ForEach(Category.expenses) { Text($0.rawValue).tag($0) }
                }
                Section {
                    if let error { Text(error).foregroundStyle(Color.appRed) }
                } footer: {
                    Text("Se resta de la cuenta monetaria.")
                }
            }
            .navigationTitle("Nuevo gasto")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Guardar") {
                        guard let v = Money.parse(amount) else { error = "Escribe un monto válido."; return }
                        let name = detail.trimmingCharacters(in: .whitespaces)
                        store.addExpense(amount: v, description: name.isEmpty ? category.rawValue : name, category: category)
                        dismiss()
                    }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}

struct AddIncomeSheet: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var amount = ""
    @State private var detail = ""
    @State private var error: String?

    var body: some View {
        NavigationStack {
            Form {
                TextField("Monto (Q)", text: $amount).keyboardType(.decimalPad)
                TextField("Descripción (ej. Salario)", text: $detail)
                if let error { Text(error).foregroundStyle(Color.appRed) }
            }
            .navigationTitle("Nuevo ingreso")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Guardar") {
                        guard let v = Money.parse(amount) else { error = "Escribe un monto válido."; return }
                        let name = detail.trimmingCharacters(in: .whitespaces)
                        store.addIncome(amount: v, description: name.isEmpty ? "Ingreso" : name)
                        dismiss()
                    }
                }
            }
        }
        .presentationDetents([.medium])
    }
}

struct TransferSheet: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var amount = "500"
    @State private var error: String?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack {
                        VStack(alignment: .leading) {
                            Text("Desde").font(.caption).foregroundStyle(Color.appMuted)
                            Text("Ahorros").bold()
                            Text(Money.format(store.data.savings)).font(.caption).foregroundStyle(Color.appMuted)
                        }
                        Spacer()
                        Image(systemName: "arrow.right").foregroundStyle(Color.appBlue)
                        Spacer()
                        VStack(alignment: .trailing) {
                            Text("Hacia").font(.caption).foregroundStyle(Color.appMuted)
                            Text("Monetaria").bold()
                            Text(Money.format(store.data.checking)).font(.caption).foregroundStyle(Color.appMuted)
                        }
                    }
                }
                Section("Monto en quetzales") {
                    TextField("Monto", text: $amount).keyboardType(.decimalPad)
                    HStack {
                        ForEach([200.0, 500, 1000], id: \.self) { v in
                            Button(Money.format(v)) { amount = String(Int(v)) }
                                .buttonStyle(.bordered)
                                .font(.footnote)
                        }
                    }
                    if let error { Text(error).foregroundStyle(Color.appRed) }
                }
            }
            .navigationTitle("Pasar dinero")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Pasar") {
                        if let problem = store.transferToChecking(Money.parse(amount) ?? 0) {
                            error = problem
                        } else {
                            dismiss()
                        }
                    }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}

struct AddSubscriptionSheet: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var amount = ""
    @State private var day = 5
    @State private var currency: Currency = .usd
    @State private var rate = ""
    @State private var error: String?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Nombre (ej. Netflix, Spotify, ChatGPT)", text: $name)
                    Picker("Moneda", selection: $currency) {
                        ForEach(Currency.allCases) { Text($0.label).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    HStack {
                        Text(currency == .usd ? "$" : "Q").foregroundStyle(Color.appMuted)
                        TextField(currency == .usd ? "Monto al mes en dólares" : "Monto al mes en quetzales", text: $amount)
                            .keyboardType(.decimalPad)
                    }
                    Stepper("Día de pago: \(day)", value: $day, in: 1...30)
                } footer: {
                    if currency == .usd, let v = Money.parse(amount), let r = Money.parse(rate) {
                        Text("≈ \(Money.format(v * r)) al mes con $1 = \(Money.format(r)).")
                    }
                }
                if currency == .usd {
                    Section {
                        HStack {
                            Text("$1 =")
                            TextField("7.70", text: $rate).keyboardType(.decimalPad)
                            Text("quetzales").foregroundStyle(Color.appMuted)
                        }
                    } header: {
                        Text("Tipo de cambio")
                    } footer: {
                        Text("Lo usa FaceApp para sumar el total del mes en quetzales. Cámbialo si tu banco te cobra otro.")
                    }
                }
                Section {
                    if let error { Text(error).foregroundStyle(Color.appRed) }
                } footer: {
                    Text("Te avisamos 3 días antes de la fecha de pago.")
                }
            }
            .onAppear { rate = String(format: "%.2f", store.data.usdRate) }
            .navigationTitle("Nueva suscripción")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Guardar") {
                        let n = name.trimmingCharacters(in: .whitespaces)
                        guard !n.isEmpty, let v = Money.parse(amount) else { error = "Revisa el nombre y el monto."; return }
                        if currency == .usd {
                            guard let r = Money.parse(rate) else { error = "Revisa el tipo de cambio."; return }
                            store.setUSDRate(r)
                        }
                        store.addSubscription(name: n, amount: v, day: day, currency: currency)
                        dismiss()
                    }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}

struct BalancesSheet: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var savings = ""
    @State private var checking = ""
    @State private var last4 = ""
    @State private var error: String?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Cuenta de ahorros (Q)", text: $savings).keyboardType(.decimalPad)
                    TextField("Cuenta monetaria (Q)", text: $checking).keyboardType(.decimalPad)
                    TextField("Últimos 4 dígitos de la tarjeta (opcional)", text: $last4).keyboardType(.numberPad)
                } footer: {
                    Text("Solo se guarda en tu iPhone. No se conecta con tu banco.")
                }
                if let error { Text(error).foregroundStyle(Color.appRed) }
            }
            .navigationTitle("Ajustar saldos")
            .navigationBarTitleDisplayMode(.inline)
            .onAppear {
                savings = store.data.savings == 0 ? "" : String(format: "%.2f", store.data.savings)
                checking = store.data.checking == 0 ? "" : String(format: "%.2f", store.data.checking)
                last4 = store.data.cardLast4
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Guardar") {
                        let s = savings.isEmpty ? 0 : Money.parse(savings)
                        let c = checking.isEmpty ? 0 : Money.parse(checking)
                        guard let s, let c else { error = "Revisa los montos."; return }
                        store.setBalances(savings: s, checking: c, cardLast4: last4)
                        dismiss()
                    }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}
