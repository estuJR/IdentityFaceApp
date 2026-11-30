import SwiftUI

// MARK: - Bloquear

/// Bloquear partes de la Mac (apps, archivos, atajos, notificaciones) sin bloquear toda la computadora.
struct LockView: View {
    @Environment(AppStore.self) private var store
    @State private var showCode = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Text("Bloquea partes de la Mac sin bloquear toda la computadora.")
                    .font(.subheadline)
                    .foregroundStyle(Color.appMuted)

                VStack(spacing: 0) {
                    ForEach(Array(MacPart.allCases.enumerated()), id: \.element) { index, part in
                        if index > 0 { RowDivider() }
                        Toggle(isOn: Binding(
                            get: { store.data.lockedParts.contains(part) },
                            set: { _ in store.toggle(part) }
                        )) {
                            HStack(spacing: 12) {
                                IconBadge(systemName: part.symbol, color: .appInk, size: 34)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(part.title)
                                    Text(part.subtitle).font(.caption).foregroundStyle(Color.appMuted)
                                }
                            }
                        }
                        .tint(.appGreen)
                        .padding(.vertical, 12)
                    }
                }
                .card()

                if store.data.macStatus == .locked {
                    Button {
                        store.unlockMac()
                    } label: {
                        Label("Desbloquear la Mac", systemImage: "lock.open")
                    }
                    .buttonStyle(.wide(.green))
                } else {
                    Button {
                        store.lockEntireMac()
                    } label: {
                        Label("Bloquear toda la Mac", systemImage: "lock.fill")
                    }
                    .buttonStyle(.wide(.red))
                }

                Button { showCode = true } label: {
                    HStack(spacing: 12) {
                        IconBadge(systemName: "key.horizontal", color: .appBlue, size: 38)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Código para desbloquear").font(.subheadline.bold()).foregroundStyle(Color.appInk)
                            Text("Desbloquea la Mac aunque no haya internet.").font(.caption).foregroundStyle(Color.appMuted)
                        }
                        Spacer()
                        Image(systemName: "chevron.right").foregroundStyle(Color.appMuted)
                    }
                    .card()
                }
                .buttonStyle(.plain)
                .padding(.top, 6)
            }
            .padding(18)
        }
        .background(Color.appBackground)
        .navigationTitle("Bloquear")
        .sheet(isPresented: $showCode) { UnlockCodeView() }
        .sensoryFeedback(.impact, trigger: store.data.lockedParts)
    }
}

// MARK: - Actividad

/// Ver qué se está haciendo en la Mac.
struct ActivityView: View {
    @Environment(AppStore.self) private var store

    var body: some View {
        let activity = store.data.activity
        let maxMinutes = Double(activity.usage.map(\.minutes).max() ?? 1)

        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Text("Lo que está pasando en tu Mac ahora.")
                    .font(.subheadline)
                    .foregroundStyle(Color.appMuted)

                DesktopPreview(activeApp: activity.activeApp, activeWindow: activity.activeWindow, dimmed: store.data.macStatus == .locked)
                    .aspectRatio(16 / 10, contentMode: .fit)
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .overlay(alignment: .topTrailing) { LiveBadge(text: "En vivo") }

                VStack(alignment: .leading, spacing: 4) {
                    Text("App activa").font(.footnote).foregroundStyle(Color.appMuted)
                    Text("\(activity.activeApp) · \(activity.activeWindow)")
                        .font(.system(size: 17, weight: .semibold))
                        .contentTransition(.opacity)
                    Text("Actualizado \(DateText.clock(activity.updatedAt))")
                        .font(.caption)
                        .foregroundStyle(Color.appMuted)
                }
                .card()

                SectionHeader("Uso de hoy · \(Self.duration(activity.totalMinutes))")
                VStack(spacing: 12) {
                    ForEach(activity.usage) { app in
                        VStack(spacing: 6) {
                            HStack {
                                Text(app.name)
                                Spacer()
                                Text(Self.duration(app.minutes)).foregroundStyle(Color.appMuted)
                            }
                            .font(.subheadline)
                            ProgressBar(fraction: Double(app.minutes) / maxMinutes, color: app.palette.color)
                        }
                    }
                }
                .card()
            }
            .padding(18)
        }
        .background(Color.appBackground)
        .navigationTitle("Actividad")
        .refreshable { await store.refreshActivity() }
        .task {
            // Actualiza cada 5 segundos mientras la pantalla está abierta.
            while !Task.isCancelled {
                await store.refreshActivity()
                try? await Task.sleep(for: .seconds(5))
            }
        }
    }

    static func duration(_ minutes: Int) -> String {
        let h = minutes / 60, m = minutes % 60
        if h == 0 { return "\(m) min" }
        return m == 0 ? "\(h) h" : "\(h) h \(String(format: "%02d", m)) min"
    }
}

// MARK: - Mensaje

/// Enviar un mensaje que aparece en la pantalla de la Mac.
struct MessageView: View {
    @Environment(AppStore.self) private var store
    @State private var draft = ""
    @FocusState private var focused: Bool

    private var presets: [String] {
        ["Ya voy para allá", "No toques mi compu 😅", "Esta Mac es de \(store.data.ownerName). Llámame al 5555-0123"]
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Text("Aparece en la pantalla de la Mac al instante.")
                    .font(.subheadline)
                    .foregroundStyle(Color.appMuted)

                TextField("Escribe algo…", text: $draft, axis: .vertical)
                    .lineLimit(4...8)
                    .focused($focused)
                    .padding(14)
                    .background(Color.appCard, in: RoundedRectangle(cornerRadius: 14))

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(presets, id: \.self) { text in
                            Button(text) { draft = text }
                                .font(.footnote)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 8)
                                .background(Color.appCard2, in: Capsule())
                                .foregroundStyle(Color.appInk)
                        }
                    }
                }

                Button {
                    store.send(message: draft)
                    if !draft.trimmingCharacters(in: .whitespaces).isEmpty { draft = "" }
                    focused = false
                } label: {
                    Label("Enviar a la Mac", systemImage: "paperplane.fill")
                }
                .buttonStyle(.wide(.blue))

                if !store.data.messages.isEmpty {
                    SectionHeader("Enviados")
                    VStack(spacing: 0) {
                        ForEach(Array(store.data.messages.prefix(10).enumerated()), id: \.element.id) { i, msg in
                            if i > 0 { RowDivider() }
                            HStack(alignment: .top) {
                                Text(msg.text).font(.subheadline)
                                Spacer()
                                Text(DateText.relative(msg.date)).font(.caption).foregroundStyle(Color.appMuted)
                            }
                            .padding(.vertical, 10)
                        }
                    }
                    .card()
                }
            }
            .padding(18)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(Color.appBackground)
        .navigationTitle("Mensaje")
    }
}

// MARK: - Foto

/// Tomar una foto con la cámara de la Mac y ver las anteriores.
struct PhotoView: View {
    @Environment(AppStore.self) private var store
    @State private var selected: CapturedPhoto?

    var body: some View {
        let photos = store.visiblePhotos

        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Text("Toma una foto con la cámara de la Mac.")
                    .font(.subheadline)
                    .foregroundStyle(Color.appMuted)

                ZStack {
                    if let latest = photos.first {
                        PersonPortrait(imageData: latest.imageData, subject: latest.subject)
                    } else {
                        Color.appCard
                        Image(systemName: "camera").font(.system(size: 36)).foregroundStyle(Color.appMuted)
                    }
                    if store.isBusy {
                        Color.black.opacity(0.4)
                        ProgressView().tint(.white)
                    }
                }
                .aspectRatio(4 / 3, contentMode: .fit)
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                .overlay(alignment: .topTrailing) {
                    if let latest = photos.first {
                        LiveBadge(text: DateText.relative(latest.date), color: latest.subject == .unknown ? .appRed.opacity(0.85) : .black.opacity(0.55), showDot: false)
                    }
                }

                Button {
                    Task { await store.takePhoto() }
                } label: {
                    Label("Tomar foto ahora", systemImage: "camera.fill")
                }
                .buttonStyle(.wide(.blue))
                .disabled(store.isBusy)

                if photos.count > 1 {
                    SectionHeader("Anteriores")
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 8) {
                        ForEach(photos.dropFirst()) { photo in
                            Button { selected = photo } label: {
                                PersonPortrait(imageData: photo.imageData, subject: photo.subject)
                                    .aspectRatio(1, contentMode: .fill)
                                    .clipShape(RoundedRectangle(cornerRadius: 12))
                                    .overlay(alignment: .bottomLeading) {
                                        if photo.subject == .unknown {
                                            Circle().fill(Color.appRed).frame(width: 10).padding(6)
                                        }
                                    }
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
            .padding(18)
        }
        .background(Color.appBackground)
        .navigationTitle("Foto")
        .sheet(item: $selected) { photo in
            PhotoDetailSheet(photo: photo)
        }
    }
}

struct PhotoDetailSheet: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    let photo: CapturedPhoto

    var body: some View {
        NavigationStack {
            VStack(spacing: 16) {
                PersonPortrait(imageData: photo.imageData, subject: photo.subject)
                    .aspectRatio(4 / 3, contentMode: .fit)
                    .clipShape(RoundedRectangle(cornerRadius: 16))
                HStack {
                    Text(DateText.relative(photo.date))
                    Spacer()
                    Pill(text: photo.subject == .unknown ? "No reconocido" : (photo.personName ?? "Reconocido"), style: photo.subject == .unknown ? .bad : .ok)
                }
                Spacer()
                Button(role: .destructive) {
                    store.deletePhoto(photo)
                    dismiss()
                } label: {
                    Label("Mandar a la papelera", systemImage: "trash")
                }
                .buttonStyle(.wide(.gray))
            }
            .padding(18)
            .background(Color.appBackground)
            .navigationTitle("Foto")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Listo") { dismiss() } } }
        }
        .presentationDetents([.medium, .large])
    }
}

// MARK: - Ajustes

struct SettingsView: View {
    @Environment(AppStore.self) private var store
    @State private var confirmReset = false
    @State private var showPair = false

    var body: some View {
        @Bindable var store = store

        Form {
            Section("Tú") {
                TextField("Tu nombre", text: Binding(get: { store.data.ownerName }, set: { store.renameOwner($0) }))
                TextField("Nombre de la Mac", text: $store.data.macName)
            }
            Section {
                VStack(alignment: .leading) {
                    Text("Sensibilidad del reconocimiento")
                    Slider(value: $store.data.matchThreshold, in: 0.2...1.0, step: 0.05) {
                        Text("Sensibilidad")
                    } minimumValueLabel: {
                        Text("Estricto").font(.caption2)
                    } maximumValueLabel: {
                        Text("Flexible").font(.caption2)
                    }
                    Text("Distancia máxima: \(store.data.matchThreshold, format: .number.precision(.fractionLength(2)))")
                        .font(.caption)
                        .foregroundStyle(Color.appMuted)
                }
            } header: {
                Text("Face ID")
            } footer: {
                Text("Mientras más estricto, más difícil que alguien parecido sea aceptado, pero también puede rechazarte a ti con mala luz.")
            }
            Section {
                if store.isPaired {
                    LabeledContent("Mac", value: store.data.macName)
                    LabeledContent("Conexión", value: store.connectionText)
                    Button("Ver la Mac") { store.showMacSimulator = true }
                    Button("Desvincular Mac", role: .destructive) { store.unpair() }
                } else {
                    Button("Vincular Mac") { showPair = true }
                    Button("Abrir Mac de demostración") { store.showMacSimulator = true }
                }
            } header: {
                Text("Mac")
            } footer: {
                Text(store.isPaired
                     ? "El iPhone y la Mac se comunican por la red Wi-Fi, con todo cifrado."
                     : "Instala FaceApp Mac en tu computadora y escanea su código QR.")
            }
            Section {
                Button("Borrar todos los datos", role: .destructive) { confirmReset = true }
            }
        }
        .scrollContentBackground(.hidden)
        .background(Color.appBackground)
        .navigationTitle("Ajustes")
        .sheet(isPresented: $showPair) { PairMacView() }
        .confirmationDialog("¿Borrar rostros, fotos, entradas y movimientos? No se puede deshacer.", isPresented: $confirmReset, titleVisibility: .visible) {
            Button("Borrar todo", role: .destructive) { store.eraseAllData() }
        }
    }
}
