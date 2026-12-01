import SwiftUI

enum HomeRoute: Hashable {
    case lock, activity, message, photo, settings, history
}

struct HomeView: View {
    @Environment(AppStore.self) private var store
    @State private var path: [HomeRoute] = []
    @State private var enrollingOwner = false

    var body: some View {
        NavigationStack(path: $path) {
            ScrollView {
                VStack(spacing: 0) {
                    ScreenHeader(caption: DateText.headerDay(), title: "Hola, \(store.data.ownerName)") {
                        HStack(spacing: 10) {
                            Button {
                                store.showMacSimulator = true
                            } label: {
                                Image(systemName: "laptopcomputer")
                                    .font(.system(size: 17, weight: .semibold))
                                    .frame(width: 40, height: 40)
                                    .background(Color.appCard2, in: Circle())
                            }
                            .accessibilityLabel("Ver la Mac")
                            NavigationLink(value: HomeRoute.settings) {
                                LetterAvatar(letter: store.data.ownerName, color: Color(hex: 0xCFE0FF))
                            }
                            .accessibilityLabel("Ajustes")
                        }
                        .foregroundStyle(Color.appInk)
                    }

                    StatusCard()
                        .onTapGesture {
                            if store.data.pendingPhotoID != nil { store.showIntruderAlert = true }
                        }

                    if !(store.owner?.hasCurrentFace ?? false) {
                        Button { enrollingOwner = true } label: {
                            HStack(spacing: 12) {
                                IconBadge(systemName: "faceid", color: .appBlue, size: 38)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(store.owner?.needsRescan == true ? "Vuelve a escanear tu rostro" : "Configura tu rostro").font(.subheadline.bold()).foregroundStyle(Color.appInk)
                                    Text(store.owner?.needsRescan == true
                                         ? "Mejoramos el reconocimiento para que no deje pasar a quien se parece a ti."
                                         : "Así la Mac te reconoce y solo bloquea a los desconocidos.")
                                        .font(.caption).foregroundStyle(Color.appMuted)
                                }
                                Spacer()
                                Image(systemName: "chevron.right").foregroundStyle(Color.appMuted)
                            }
                            .card()
                        }
                        .buttonStyle(.plain)
                        .padding(.top, 10)
                    }

                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                        HomeTile(route: .lock, symbol: "lock", color: .appRed, title: "Bloquear", subtitle: "Apps, archivos y más")
                        HomeTile(route: .activity, symbol: "waveform.path.ecg", color: .appGreen, title: "Actividad", subtitle: "Ver la Mac en vivo")
                        HomeTile(route: .message, symbol: "message", color: .appBlue, title: "Mensaje", subtitle: "Escribir en la pantalla")
                        HomeTile(route: .photo, symbol: "camera", color: .appOrange, title: "Foto", subtitle: "Tomar con la cámara")
                    }
                    .padding(.top, 12)

                    HStack {
                        SectionHeader("Entradas recientes")
                        NavigationLink("Ver todo", value: HomeRoute.history)
                            .font(.footnote)
                            .padding(.top, 8)
                    }
                    EntryList(entries: Array(store.data.entries.prefix(4)))
                }
                .padding(.horizontal, 18)
                .padding(.bottom, 24)
            }
            .background(Color.appBackground)
            .toolbar(.hidden, for: .navigationBar)
            .fullScreenCover(isPresented: $enrollingOwner) {
                if let owner = store.owner {
                    FaceEnrollmentView(personName: owner.name) { prints, thumb in
                        store.setFace(for: owner.id, prints: prints, thumbnail: thumb)
                    }
                }
            }
            .navigationDestination(for: HomeRoute.self) { route in
                switch route {
                case .lock: LockView()
                case .activity: ActivityView()
                case .message: MessageView()
                case .photo: PhotoView()
                case .settings: SettingsView()
                case .history: HistoryView()
                }
            }
        }
    }
}

struct StatusCard: View {
    @Environment(AppStore.self) private var store

    var body: some View {
        let bad = store.data.macStatus == .locked
        let scanning = store.data.macStatus == .scanning
        let color: Color = bad ? .appRed : scanning ? .appAmber : .appGreen

        HStack(spacing: 12) {
            Image(systemName: bad ? "exclamationmark.shield" : scanning ? "faceid" : "checkmark.shield")
                .font(.system(size: 22, weight: .semibold))
                .foregroundStyle(color)
                .symbolEffect(.pulse, isActive: scanning)
                .frame(width: 46, height: 46)
                .background(color.opacity(0.17), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            VStack(alignment: .leading, spacing: 3) {
                Text(store.data.macName).font(.system(size: 16, weight: .semibold))
                HStack(spacing: 6) {
                    Circle().fill(color).frame(width: 8, height: 8)
                    Text(store.statusText)
                        .font(.footnote)
                        .foregroundStyle(Color.appMuted)
                }
            }
            Spacer(minLength: 0)
            if bad && store.data.pendingPhotoID != nil {
                Image(systemName: "chevron.right").foregroundStyle(Color.appMuted)
            }
        }
        .card(background: LinearGradient(
            colors: [bad ? Color(hex: 0x4A1512) : Color(hex: 0x123524), .appCard],
            startPoint: .topLeading, endPoint: UnitPoint(x: 0.7, y: 0.7)
        ))
        .animation(.easeInOut, value: store.data.macStatus)
    }
}

struct HomeTile: View {
    let route: HomeRoute
    let symbol: String
    let color: Color
    let title: String
    let subtitle: String

    var body: some View {
        NavigationLink(value: route) {
            VStack(alignment: .leading, spacing: 10) {
                IconBadge(systemName: symbol, color: color, size: 38, corner: 12)
                Spacer(minLength: 0)
                Text(title).font(.system(size: 15, weight: .semibold)).foregroundStyle(Color.appInk)
                Text(subtitle).font(.caption).foregroundStyle(Color.appMuted).lineLimit(2)
            }
            .frame(maxWidth: .infinity, minHeight: 112, alignment: .leading)
            .card()
        }
        .buttonStyle(.plain)
    }
}

/// Lista de entradas a la Mac (reconocido, familia, rechazado…).
struct EntryList: View {
    let entries: [LoginEntry]

    var body: some View {
        VStack(spacing: 0) {
            if entries.isEmpty {
                Text("Todavía no hay entradas.")
                    .font(.subheadline)
                    .foregroundStyle(Color.appMuted)
                    .padding(.vertical, 14)
            }
            ForEach(Array(entries.enumerated()), id: \.element.id) { index, entry in
                if index > 0 { RowDivider() }
                HStack(spacing: 12) {
                    IconBadge(systemName: entry.kind.isBad ? "xmark" : "checkmark", color: entry.kind.isBad ? .appRed : .appGreen, size: 34, corner: 17)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(entry.title).font(.subheadline)
                        Text(DateText.relative(entry.date)).font(.caption).foregroundStyle(Color.appMuted)
                    }
                    Spacer()
                    Pill(text: entry.kind.label, style: entry.kind.isBad ? .bad : .ok)
                }
                .padding(.vertical, 11)
            }
        }
        .card(padding: 14)
        .padding(.vertical, 0)
    }
}

struct HistoryView: View {
    @Environment(AppStore.self) private var store

    var body: some View {
        ScrollView {
            EntryList(entries: store.data.entries)
                .padding(18)
        }
        .background(Color.appBackground)
        .navigationTitle("Entradas")
    }
}

#Preview {
    HomeView()
        .environment(AppStore(inMemory: true))
        .preferredColorScheme(.dark)
}
