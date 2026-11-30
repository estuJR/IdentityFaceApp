import PhotosUI
import SwiftUI

/// Alerta: alguien que no es Dueño ni Familia entró a la Mac. El dueño acepta o rechaza.
struct IntruderAlertSheet: View {
    @Environment(AppStore.self) private var store
    @State private var showCode = false

    var body: some View {
        let photo = store.pendingPhoto

        ScrollView {
            VStack(spacing: 16) {
                // Encabezado
                HStack(spacing: 12) {
                    IconBadge(systemName: "exclamationmark.shield.fill", color: .appRed, size: 46, corner: 14)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Alguien entró a tu Mac")
                            .font(.title3.bold())
                        Text(photo.map { DateText.relative($0.date) } ?? "Ahora")
                            .font(.subheadline)
                            .foregroundStyle(Color.appMuted)
                    }
                    Spacer(minLength: 0)
                }

                // Foto
                PhotoFrame(imageData: photo?.imageData, subject: .unknown)
                    .overlay(alignment: .topTrailing) {
                        LiveBadge(text: "No reconocido", color: .appRed.opacity(0.85), showDot: false)
                    }

                // Detalles
                VStack(spacing: 0) {
                    DetailRow(symbol: "laptopcomputer", title: "Mac", value: store.data.macName)
                    RowDivider()
                    DetailRow(symbol: "person.crop.circle.badge.xmark", title: "Rostro", value: "No es Dueño ni Familia")
                    RowDivider()
                    DetailRow(symbol: "lock.fill", title: "Estado", value: "Bloqueada")
                }
                .card(padding: 14)

                // Decisión
                VStack(spacing: 10) {
                    Button {
                        store.decide(accept: true)
                    } label: {
                        Label("Aceptar y desbloquear", systemImage: "checkmark")
                    }
                    .buttonStyle(.wide(.blue))

                    Button {
                        store.decide(accept: false)
                    } label: {
                        Label("Rechazar", systemImage: "xmark")
                    }
                    .buttonStyle(.wide(.red))

                    Text("Si aceptas, la Mac se libera y la foto se manda a la Papelera. Si rechazas, sigue bloqueada y la foto se guarda.")
                        .font(.caption)
                        .foregroundStyle(Color.appMuted)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                }

                // Sin internet
                Button { showCode = true } label: {
                    HStack(spacing: 12) {
                        IconBadge(systemName: "key.horizontal", color: .appBlue, size: 34)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("¿La Mac no tiene internet?").font(.subheadline.bold()).foregroundStyle(Color.appInk)
                            Text("Ver el código para desbloquearla").font(.caption).foregroundStyle(Color.appMuted)
                        }
                        Spacer(minLength: 0)
                        Image(systemName: "chevron.right").foregroundStyle(Color.appMuted)
                    }
                    .card(padding: 12)
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 20)
            .padding(.top, 24)
            .padding(.bottom, 20)
        }
        .background(Color.appBackground)
        .presentationDragIndicator(.visible)
        .sensoryFeedback(.warning, trigger: store.showIntruderAlert)
        .sheet(isPresented: $showCode) { UnlockCodeView() }
    }
}

private struct DetailRow: View {
    let symbol: String
    let title: String
    let value: String

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: symbol)
                .frame(width: 22)
                .foregroundStyle(Color.appMuted)
            Text(title).foregroundStyle(Color.appMuted)
            Spacer(minLength: 8)
            Text(value)
                .multilineTextAlignment(.trailing)
                .lineLimit(2)
        }
        .font(.subheadline)
        .padding(.vertical, 10)
    }
}

/// Simulador de la Mac: muestra lo que pasa en su pantalla y permite simular quién entra.
/// Sirve para probar todo mientras se construye el agente de macOS.
struct MacSimulatorView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var pickerItem: PhotosPickerItem?
    @State private var showPair = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    MacScreen()
                        .aspectRatio(16 / 10, contentMode: .fit)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .padding(8)
                        .background(Color(hex: 0x2A2C31), in: RoundedRectangle(cornerRadius: 18, style: .continuous))

                    ConnectionCard(showPair: $showPair)

                    if store.mac.isSimulated {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Simular un inicio de sesión").font(.headline)
                        Text("Así reacciona la Mac después de que alguien pone la contraseña.")
                            .font(.footnote)
                            .foregroundStyle(Color.appMuted)

                        Button {
                            Task { await store.simulateLogin(.stranger) }
                        } label: {
                            Label("Entra alguien desconocido", systemImage: "person.fill.questionmark")
                        }
                        .buttonStyle(.wide(.red))

                        ForEach(store.data.people) { person in
                            Button {
                                Task { await store.simulateLogin(.person(person)) }
                            } label: {
                                Text("Entra \(person.name) (\(person.role == .owner ? "dueño" : person.relation.lowercased()))")
                            }
                            .buttonStyle(.wide(.gray))
                        }

                        PhotosPicker(selection: $pickerItem, matching: .images) {
                            Label("Entra alguien con una foto real", systemImage: "photo")
                                .frame(maxWidth: .infinity, minHeight: 50)
                                .background(Color.appCard2, in: RoundedRectangle(cornerRadius: 14))
                                .font(.system(size: 16, weight: .semibold))
                        }
                        Text("Con una foto real se hace el análisis biométrico de verdad contra los rostros registrados en Face ID.")
                            .font(.caption)
                            .foregroundStyle(Color.appMuted)
                    }
                    .card()
                    }

                    VStack(alignment: .leading, spacing: 10) {
                        FlowStep(n: 1, title: "Contraseña", text: "La Mac pide la contraseña normal de macOS.")
                        FlowStep(n: 2, title: "Foto y análisis", text: "Al entrar toma una foto y compara el rostro con Dueño y Familia.")
                        FlowStep(n: 3, title: "Bloqueo y alerta", text: "Si no coincide, bloquea apps, archivos, atajos y notificaciones, y te avisa.")
                        FlowStep(n: 4, title: "Tú decides", text: "Aceptas o rechazas desde el iPhone; al aceptar, la foto va a la papelera.")
                    }
                    .card()
                }
                .padding(18)
            }
            .background(Color.appBackground)
            .navigationTitle(store.data.macName)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Listo") { dismiss() } }
            }
            .sheet(isPresented: $showPair) { PairMacView() }
            .onChange(of: pickerItem) { _, item in
                guard let item else { return }
                Task {
                    if let raw = try? await item.loadTransferable(type: Data.self), let image = UIImage(data: raw) {
                        await store.simulateLogin(.image(image))
                    }
                    pickerItem = nil
                }
            }
        }
    }
}

/// Estado de la conexión con la Mac real (o aviso de modo demostración).
struct ConnectionCard: View {
    @Environment(AppStore.self) private var store
    @Binding var showPair: Bool
    @State private var confirmUnpair = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if store.mac.isSimulated {
                HStack(spacing: 12) {
                    IconBadge(systemName: "laptopcomputer.trianglebadge.exclamationmark", color: .appAmber, size: 38)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Modo demostración").font(.subheadline.bold())
                        Text("Todavía no hay una Mac vinculada. Abre FaceApp Mac y escanea su código.")
                            .font(.caption).foregroundStyle(Color.appMuted)
                    }
                }
                Button { showPair = true } label: { Label("Vincular mi Mac", systemImage: "qrcode.viewfinder") }
                    .buttonStyle(.wide(.blue))
            } else {
                HStack(spacing: 12) {
                    IconBadge(systemName: store.macOnline ? "wifi" : "wifi.slash", color: store.macOnline ? .appGreen : .appRed, size: 38)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(store.data.macName).font(.subheadline.bold())
                        Text(store.connectionText).font(.caption).foregroundStyle(Color.appMuted)
                    }
                    Spacer()
                }
                if let report = store.macReport {
                    VStack(alignment: .leading, spacing: 6) {
                        CheckRow(ok: report.facesWithPhotos > 0, text: report.facesWithPhotos > 0 ? "\(report.facesWithPhotos) rostros sincronizados" : "La Mac todavía no tiene rostros: registra el tuyo en Face ID")
                        CheckRow(ok: report.cameraAllowed, text: report.cameraAllowed ? "Cámara de la Mac permitida" : "Falta permitir la cámara en la Mac")
                        CheckRow(ok: report.accessibilityAllowed, text: report.accessibilityAllowed ? "Bloqueo de atajos disponible" : "Para bloquear atajos, permite Accesibilidad en la Mac")
                    }
                }
                CheckRow(ok: store.alertsReady && store.cloudDiagnosis == "Alertas fuera de casa activas",
                         text: store.cloudDiagnosis.isEmpty ? "Revisando iCloud…" : store.cloudDiagnosis)
                Button {
                    Task { await store.recheckCloud() }
                } label: {
                    Label("Revisar iCloud", systemImage: "arrow.clockwise.icloud")
                }
                .font(.footnote)
                Button("Desvincular", role: .destructive) { confirmUnpair = true }
                    .font(.footnote)
            }
        }
        .card()
        .confirmationDialog("¿Desvincular \(store.data.macName)?", isPresented: $confirmUnpair, titleVisibility: .visible) {
            Button("Desvincular", role: .destructive) { store.unpair() }
        }
    }
}

private struct CheckRow: View {
    let ok: Bool
    let text: String
    var body: some View {
        Label(text, systemImage: ok ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
            .font(.caption)
            .foregroundStyle(ok ? Color.appGreen : Color.appAmber)
    }
}

private struct FlowStep: View {
    let n: Int
    let title: String
    let text: String

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Text("\(n)")
                .font(.footnote.bold())
                .frame(width: 24, height: 24)
                .background(Color.appBlue.opacity(0.2), in: Circle())
                .foregroundStyle(Color.appBlue)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.subheadline.bold())
                Text(text).font(.footnote).foregroundStyle(Color.appMuted)
            }
        }
    }
}

/// La pantalla de la Mac según el estado actual.
struct MacScreen: View {
    @Environment(AppStore.self) private var store

    var body: some View {
        let status = store.data.macStatus
        ZStack {
            DesktopPreview(
                activeApp: store.data.activity.activeApp,
                activeWindow: store.data.activity.activeWindow,
                dimmed: status != .protected || store.data.lockedParts.contains(.apps)
            )

            switch status {
            case .scanning:
                Color.black.opacity(0.55)
                VStack(spacing: 8) {
                    Image(systemName: "faceid")
                        .font(.system(size: 34))
                        .foregroundStyle(Color.appBlue)
                        .symbolEffect(.pulse)
                    Text("Verificando rostro…").font(.subheadline.bold())
                    Text("Tomando foto con la cámara").font(.caption).foregroundStyle(.white.opacity(0.7))
                }
                .foregroundStyle(.white)
                Circle().fill(Color.appGreen).frame(width: 6).frame(maxHeight: .infinity, alignment: .top).padding(.top, 3)
            case .locked:
                Color.black.opacity(0.75)
                VStack(spacing: 8) {
                    Image(systemName: "lock.fill").font(.system(size: 30)).foregroundStyle(Color.appRed)
                    Text("Esta Mac está protegida").font(.subheadline.bold())
                    Text(store.data.pendingPhotoID != nil
                         ? "Rostro no reconocido. Se envió una alerta al dueño. Esperando su aprobación…"
                         : "Bloqueada por el dueño desde su iPhone.")
                        .font(.caption)
                        .multilineTextAlignment(.center)
                        .foregroundStyle(.white.opacity(0.75))
                        .padding(.horizontal, 30)
                }
                .foregroundStyle(.white)
            case .protected:
                if !store.data.lockedParts.isEmpty {
                    VStack(alignment: .trailing, spacing: 4) {
                        ForEach(MacPart.allCases.filter { store.data.lockedParts.contains($0) }) { part in
                            Label(part.macBadge, systemImage: part.symbol)
                                .font(.system(size: 9, weight: .semibold))
                                .padding(.horizontal, 7)
                                .padding(.vertical, 3)
                                .background(.black.opacity(0.6), in: Capsule())
                                .foregroundStyle(.white)
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                    .padding(.top, 20)
                    .padding(.trailing, 8)
                }
                if let message = store.data.currentMessage {
                    VStack(spacing: 6) {
                        Text("Mensaje de \(store.data.ownerName) · iPhone").font(.system(size: 9)).foregroundStyle(.secondary)
                        Text(message.text).font(.system(size: 13, weight: .semibold)).multilineTextAlignment(.center)
                        Button("OK") { store.dismissMacMessage() }
                            .font(.system(size: 11, weight: .semibold))
                            .buttonStyle(.borderedProminent)
                            .controlSize(.mini)
                    }
                    .padding(12)
                    .frame(maxWidth: 230)
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
                }
                if let name = store.welcomeName {
                    Label("Bienvenido, \(name)", systemImage: "checkmark")
                        .font(.system(size: 11, weight: .semibold))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(Color.appGreen.opacity(0.9), in: Capsule())
                        .foregroundStyle(Color(hex: 0x05230F))
                        .frame(maxHeight: .infinity, alignment: .bottom)
                        .padding(.bottom, 30)
                        .transition(.scale.combined(with: .opacity))
                }
            }
        }
        .animation(.easeInOut(duration: 0.3), value: status)
        .animation(.spring, value: store.welcomeName)
    }
}
