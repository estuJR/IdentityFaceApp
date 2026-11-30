import AppKit
import Combine
import CoreImage.CIFilterBuiltins
import SwiftUI

// MARK: - Ventana de ajustes

struct SettingsView: View {
    @Environment(Agent.self) private var agent
    @State private var confirmReset = false
    @State private var forgetting: FaceSource?
    @State private var copied = false
    @State private var cameraAllowed = CameraCapture.isAuthorized
    @State private var accessibilityAllowed = LockController.accessibilityAllowed

    var body: some View {
        @Bindable var agent = agent

        Form {
            Section {
                HStack(alignment: .top, spacing: 16) {
                    QRCodeView(text: agent.pairing.link)
                        .frame(width: 150, height: 150)
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Vincular tu iPhone").font(.headline)
                        Text("En el iPhone abre FaceApp → toca tu inicial (Ajustes) → **Vincular Mac** y escanea este código. Los dos tienen que estar en la misma red Wi-Fi.")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                        HStack {
                            Button(copied ? "Copiado" : "Copiar enlace") {
                                NSPasteboard.general.clearContents()
                                NSPasteboard.general.setString(agent.pairing.link, forType: .string)
                                copied = true
                            }
                            Button("Código nuevo…") { confirmReset = true }
                        }
                    }
                }
                LabeledContent("iPhone") {
                    Text(agent.phonesConnected > 0 ? "Conectado\(agent.phoneName.map { " · \($0)" } ?? "")" : "No conectado")
                        .foregroundStyle(agent.phonesConnected > 0 ? .green : .secondary)
                }
                if let problem = agent.networkProblem {
                    Text("Red: \(problem)").font(.caption).foregroundStyle(.red)
                }
                LabeledContent("Fuera de casa (iCloud)") {
                    Text(agent.cloudStatus).foregroundStyle(agent.cloudOK ? .green : .orange)
                }
                Button("Probar alerta en el iPhone") {
                    Task { await agent.sendTestAlert() }
                }
                .disabled(!agent.cloudOK)
                if let note = agent.cloudTestNote {
                    Text(note).font(.caption).foregroundStyle(.secondary)
                }
                Text("Para recibir alertas fuera de casa, el iPhone y la Mac deben tener la misma cuenta de iCloud.")
                    .font(.caption).foregroundStyle(.secondary)
            } header: {
                Text("iPhone")
            }

            Section("Rostros") {
                LabeledContent("Personas con rostro", value: "\(agent.peopleWithFaces) de \(agent.profiles.count)")
                ForEach(agent.faceSources) { source in
                    HStack {
                        Image(systemName: "iphone")
                        VStack(alignment: .leading, spacing: 2) {
                            Text(source.deviceName)
                            Text(source.profiles.map(\.name).joined(separator: ", "))
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button("Olvidar") { forgetting = source }
                    }
                }
                if !agent.ownerHasFace {
                    Text("Registra tu rostro en el iPhone (pestaña Face ID). Mientras no haya un rostro del dueño, la Mac no bloquea a nadie.")
                        .font(.caption)
                        .foregroundStyle(.orange)
                }
                Button(agent.isTesting ? "Mirando a la cámara…" : "Probar reconocimiento (sin bloquear)") {
                    Task {
                        await agent.testRecognition()
                        cameraAllowed = CameraCapture.isAuthorized
                    }
                }
                .disabled(agent.isTesting)
                if let result = agent.testResult {
                    HStack(spacing: 12) {
                        if let photo = result.photo {
                            Image(nsImage: photo).resizable().scaledToFill()
                                .frame(width: 72, height: 54)
                                .clipShape(RoundedRectangle(cornerRadius: 6))
                        }
                        Label(result.text, systemImage: result.ok ? "checkmark.circle.fill" : "xmark.circle.fill")
                            .foregroundStyle(result.ok ? .green : .orange)
                    }
                }
                Text(agent.lastCheck).font(.caption).foregroundStyle(.secondary)
            }

            Section("Permisos") {
                PermissionRow(title: "Cámara", detail: "Para tomar la foto al iniciar sesión.", allowed: cameraAllowed) {
                    Task {
                        cameraAllowed = await CameraCapture.requestAccess()
                        if !cameraAllowed {
                            NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Camera")!)
                        }
                    }
                }
                PermissionRow(title: "Accesibilidad", detail: "Para bloquear los atajos de teclado.", allowed: accessibilityAllowed) {
                    LockController.askForAccessibility()
                    NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
                }
                if let problem = agent.notificationsProblem {
                    Text(problem).font(.caption).foregroundStyle(.orange)
                }
            }

            Section("General") {
                Toggle("Abrir FaceApp al iniciar sesión", isOn: $agent.launchAtLogin)
                Text("Así, cada vez que alguien ponga la contraseña, FaceApp toma la foto y verifica quién es.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .frame(width: 520)
        .frame(minHeight: 600)
        .onReceive(Timer.publish(every: 2, on: .main, in: .common).autoconnect()) { _ in
            cameraAllowed = CameraCapture.isAuthorized
            accessibilityAllowed = LockController.accessibilityAllowed
        }
        .confirmationDialog("¿Crear un código nuevo? El iPhone tendrá que escanearlo otra vez.", isPresented: $confirmReset) {
            Button("Crear código nuevo", role: .destructive) { agent.resetPairing() }
        }
        .confirmationDialog("¿Olvidar los rostros de \(forgetting?.deviceName ?? "este iPhone")? Esas personas ya no podrán entrar hasta que el iPhone los mande otra vez.",
                            isPresented: Binding(get: { forgetting != nil }, set: { if !$0 { forgetting = nil } }),
                            titleVisibility: .visible) {
            Button("Olvidar", role: .destructive) {
                if let forgetting { agent.forgetFaces(from: forgetting) }
                forgetting = nil
            }
        }
    }
}

private struct PermissionRow: View {
    let title: String
    let detail: String
    let allowed: Bool
    let action: () -> Void

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                Text(detail).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            if allowed {
                Label("Permitido", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
            } else {
                Button("Permitir…", action: action)
            }
        }
    }
}

/// Código QR con el enlace de vinculación.
struct QRCodeView: View {
    let text: String

    var body: some View {
        if let image = Self.make(text) {
            Image(nsImage: image)
                .interpolation(.none)
                .resizable()
                .scaledToFit()
                .padding(8)
                .background(.white, in: RoundedRectangle(cornerRadius: 10))
        } else {
            Color.gray
        }
    }

    static func make(_ text: String) -> NSImage? {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(text.utf8)
        filter.correctionLevel = "M"
        guard let output = filter.outputImage?.transformed(by: CGAffineTransform(scaleX: 8, y: 8)),
              let cg = CIContext().createCGImage(output, from: output.extent)
        else { return nil }
        return NSImage(cgImage: cg, size: NSSize(width: output.extent.width, height: output.extent.height))
    }
}

// MARK: - Pantalla de bloqueo

struct LockScreenView: View {
    @Environment(Agent.self) private var agent
    @State private var trying = false

    var body: some View {
        ZStack {
            LinearGradient(colors: [Color(red: 0.12, green: 0.03, blue: 0.03), .black], startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea()

            VStack(spacing: 18) {
                Image(systemName: "lock.shield.fill")
                    .font(.system(size: 64))
                    .foregroundStyle(Color(red: 1, green: 0.27, blue: 0.23))
                Text("Esta Mac está protegida")
                    .font(.system(size: 34, weight: .bold))
                Text(mainText)
                    .font(.title3)
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.white.opacity(0.75))
                    .frame(maxWidth: 560)

                if let message = agent.lastMessage {
                    VStack(spacing: 4) {
                        Text("Mensaje de \(agent.ownerName)").font(.caption).foregroundStyle(.white.opacity(0.6))
                        Text(message).font(.title3.weight(.semibold))
                    }
                    .padding(16)
                    .background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 14))
                }

                Label(agent.phonesConnected > 0 ? "El iPhone de \(agent.ownerName) está conectado" : "El iPhone no está conectado",
                      systemImage: agent.phonesConnected > 0 ? "iphone" : "iphone.slash")
                    .font(.callout)
                    .foregroundStyle(.white.opacity(0.6))

                Button {
                    trying = true
                    Task {
                        await agent.retryFromLockScreen()
                        trying = false
                    }
                } label: {
                    Label(trying ? "Mirando a la cámara…" : "Soy yo: verificar mi rostro", systemImage: "faceid")
                        .font(.headline)
                        .padding(.horizontal, 22)
                        .padding(.vertical, 12)
                        .background(Color(red: 0.31, green: 0.55, blue: 1), in: Capsule())
                }
                .buttonStyle(.plain)
                .disabled(trying)
                .padding(.top, 8)

                if let note = agent.lockScreenNote {
                    Text(note).font(.callout).foregroundStyle(.orange)
                }
            }
            .foregroundStyle(.white)
            .padding(40)
        }
    }

    private var mainText: String {
        switch agent.lockReason {
        case .manual:
            "\(agent.ownerName.capitalized) bloqueó esta Mac desde su iPhone."
        default:
            "Rostro no reconocido. Se envió una alerta al dueño y se están bloqueando apps, archivos, atajos y notificaciones. Esperando su aprobación…"
        }
    }
}
