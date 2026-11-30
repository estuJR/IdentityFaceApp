import SwiftUI

/// App de la Mac. Vive en la barra de menú (sin ícono en el Dock).
@main
struct IdentityFaceMacApp: App {
    @State private var agent = Agent.shared

    init() {
        Agent.shared.start()
    }

    var body: some Scene {
        MenuBarExtra {
            MenuView()
                .environment(agent)
        } label: {
            Image(systemName: agent.status == .locked ? "lock.shield.fill" : "faceid")
        }
        .menuBarExtraStyle(.window)
    }
}

struct MenuView: View {
    @Environment(Agent.self) private var agent

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                Image(systemName: statusSymbol)
                    .font(.title2)
                    .foregroundStyle(statusColor)
                VStack(alignment: .leading, spacing: 2) {
                    Text("FaceApp").font(.headline)
                    Text(statusText).font(.caption).foregroundStyle(.secondary)
                }
            }

            Divider()

            Label(agent.phonesConnected > 0 ? "iPhone conectado" : "iPhone no conectado",
                  systemImage: agent.phonesConnected > 0 ? "iphone" : "iphone.slash")
                .font(.callout)
                .foregroundStyle(agent.phonesConnected > 0 ? .green : .secondary)
            Label("\(agent.peopleWithFaces) \(agent.peopleWithFaces == 1 ? "rostro registrado" : "rostros registrados")", systemImage: "faceid")
                .font(.callout)
            Text(agent.lastCheck)
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            Divider()

            Button("Probar reconocimiento") {
                agent.openSettings()
                Task { await agent.testRecognition() }
            }
            Button("Abrir FaceApp…") { agent.openSettings() }
            Button("Salir de FaceApp") { NSApp.terminate(nil) }
        }
        .buttonStyle(.plain)
        .padding(14)
        .frame(width: 280)
    }

    private var statusSymbol: String {
        switch agent.status {
        case .protected: "checkmark.shield.fill"
        case .scanning: "faceid"
        case .locked: "lock.shield.fill"
        }
    }

    private var statusColor: Color {
        switch agent.status {
        case .protected: .green
        case .scanning: .yellow
        case .locked: .red
        }
    }

    private var statusText: String {
        switch agent.status {
        case .protected: agent.ownerHasFace ? "Protegida" : "Falta registrar tu rostro"
        case .scanning: "Verificando rostro…"
        case .locked: "Bloqueada"
        }
    }
}
