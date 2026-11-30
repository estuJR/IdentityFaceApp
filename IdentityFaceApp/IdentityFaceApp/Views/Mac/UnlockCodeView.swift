import LocalAuthentication
import SwiftUI

/// Código de 6 números para desbloquear la Mac sin internet.
/// Para verlo se pide el Face ID (o el código) del iPhone.
struct UnlockCodeView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var unlocked = false
    @State private var authError: String?

    var body: some View {
        NavigationStack {
            VStack(spacing: 22) {
                Spacer(minLength: 0)
                if let key = store.pairingKey {
                    if unlocked {
                        TimelineView(.periodic(from: .now, by: 1)) { context in
                            let code = OfflineCode.code(pairingKey: key, at: context.date)
                            let left = OfflineCode.secondsLeft(at: context.date)
                            VStack(spacing: 18) {
                                Text("\(code.prefix(3)) \(code.suffix(3))")
                                    .font(.system(size: 52, weight: .bold, design: .monospaced))
                                    .contentTransition(.numericText())
                                    .textSelection(.enabled)
                                ZStack {
                                    Circle().stroke(Color.appCard2, lineWidth: 6)
                                    Circle()
                                        .trim(from: 0, to: Double(left) / OfflineCode.period)
                                        .stroke(left <= 5 ? Color.appAmber : Color.appBlue, style: StrokeStyle(lineWidth: 6, lineCap: .round))
                                        .rotationEffect(.degrees(-90))
                                        .animation(.linear(duration: 1), value: left)
                                    Text("\(left)").font(.headline.monospacedDigit())
                                }
                                .frame(width: 54, height: 54)
                                Text("Cambia en \(left) s")
                                    .font(.footnote)
                                    .foregroundStyle(Color.appMuted)
                            }
                        }
                    } else {
                        Image(systemName: "faceid")
                            .font(.system(size: 60))
                            .foregroundStyle(Color.appBlue)
                        Button("Ver código con Face ID") { authenticate() }
                            .buttonStyle(.wide(.blue))
                            .padding(.horizontal, 30)
                        if let authError {
                            Text(authError).font(.footnote).foregroundStyle(Color.appRed)
                        }
                    }

                    VStack(alignment: .leading, spacing: 8) {
                        Label("Funciona aunque la Mac o el iPhone no tengan internet.", systemImage: "wifi.slash")
                        Label("Escríbelo en la pantalla de bloqueo de la Mac, o díctalo por teléfono a quien esté frente a ella.", systemImage: "phone")
                        Label("Desbloquear con el código es como tocar Aceptar: la foto se va a la Papelera.", systemImage: "trash")
                    }
                    .font(.footnote)
                    .foregroundStyle(Color.appMuted)
                    .padding(.horizontal, 24)
                } else {
                    Image(systemName: "laptopcomputer.trianglebadge.exclamationmark")
                        .font(.system(size: 50))
                        .foregroundStyle(Color.appAmber)
                    Text("Primero vincula tu Mac en Ajustes → Vincular Mac.")
                        .multilineTextAlignment(.center)
                        .foregroundStyle(Color.appMuted)
                }
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity)
            .background(Color.appBackground)
            .navigationTitle("Código para desbloquear")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Listo") { dismiss() } } }
            .onAppear { if store.pairingKey != nil { authenticate() } }
        }
    }

    private func authenticate() {
        let context = LAContext()
        var error: NSError?
        guard context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &error) else {
            authError = "Configura Face ID o un código en tu iPhone para usar esto."
            return
        }
        Task {
            do {
                let ok = try await context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: "Ver el código para desbloquear tu Mac")
                unlocked = ok
                authError = nil
            } catch {
                authError = "No se pudo verificar que eres tú."
            }
        }
    }
}
