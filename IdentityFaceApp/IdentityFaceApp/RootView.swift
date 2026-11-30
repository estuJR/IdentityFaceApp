import SwiftUI

/// Pestañas principales: Home, Face ID, Days y Bank (como en el cuaderno y el prototipo).
struct RootView: View {
    @Environment(AppStore.self) private var store

    var body: some View {
        @Bindable var store = store

        TabView(selection: $store.selectedTab) {
            Tab("Home", systemImage: "house", value: AppTab.home) {
                HomeView()
            }
            Tab("Face ID", systemImage: "faceid", value: AppTab.faceID) {
                FaceIDView()
            }
            Tab("Days", systemImage: "calendar", value: AppTab.days) {
                DaysView()
            }
            Tab("Bank", systemImage: "creditcard", value: AppTab.bank) {
                BankView()
            }
        }
        .overlay(alignment: .top) {
            if store.showBanner {
                IntruderBanner {
                    store.showBanner = false
                    store.showIntruderAlert = true
                }
                .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .overlay(alignment: .bottom) {
            if let toast = store.toast {
                ToastView(text: toast)
                    .padding(.bottom, 96)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.spring(duration: 0.35), value: store.showBanner)
        .animation(.spring(duration: 0.35), value: store.toast)
        .sheet(isPresented: $store.showIntruderAlert) {
            IntruderAlertSheet()
                .presentationDetents([.large])
        }
        .sheet(isPresented: $store.showMacSimulator) {
            MacSimulatorView()
        }
        .onOpenURL { url in
            // Enlace identityface://pair?… (desde la Mac con "Copiar enlace" o AirDrop).
            if let info = PairingInfo(link: url.absoluteString) {
                store.pair(with: info)
            }
        }
    }
}

/// Aviso que baja desde arriba cuando la Mac detecta un rostro desconocido.
struct IntruderBanner: View {
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                IconBadge(systemName: "exclamationmark.shield", color: .appRed, size: 36)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Identity FaceApp").font(.subheadline.bold())
                    Text("Rostro no reconocido en tu Mac. Toca para decidir.")
                        .font(.footnote)
                        .foregroundStyle(Color.appMuted)
                }
                Spacer(minLength: 0)
            }
            .padding(12)
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 20).stroke(Color.appRed.opacity(0.4)))
            .padding(.horizontal, 12)
        }
        .buttonStyle(.plain)
    }
}

struct ToastView: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.subheadline.weight(.medium))
            .multilineTextAlignment(.center)
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background(.regularMaterial, in: Capsule())
            .padding(.horizontal, 24)
    }
}
