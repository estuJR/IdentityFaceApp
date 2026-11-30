import SwiftUI
import Vision
import VisionKit

/// Vincular el iPhone con la app de la Mac escaneando su código QR (o pegando el enlace).
struct PairMacView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var link = ""
    @State private var error: String?
    @State private var scanning = QRScanner.isAvailable

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Text("En tu Mac abre **FaceApp Mac** (el ícono de Face ID en la barra de menú) → **Abrir FaceApp…** y escanea el código QR. El iPhone y la Mac tienen que estar en la misma red Wi-Fi.")
                        .font(.subheadline)
                        .foregroundStyle(Color.appMuted)

                    if scanning {
                        QRScanner { text in
                            if let info = PairingInfo(link: text) {
                                pair(info)
                            }
                        }
                        .frame(height: 320)
                        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 18).stroke(Color.appBlue.opacity(0.5), lineWidth: 2))
                    } else {
                        Label("La cámara no está disponible aquí. Pega el enlace que copiaste en la Mac (\"Copiar enlace\").", systemImage: "qrcode")
                            .font(.footnote)
                            .foregroundStyle(Color.appMuted)
                            .card()
                    }

                    SectionHeader("O pega el enlace")
                    TextField("identityface://pair?…", text: $link, axis: .vertical)
                        .lineLimit(2...4)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .font(.footnote.monospaced())
                        .padding(12)
                        .background(Color.appCard, in: RoundedRectangle(cornerRadius: 12))
                    HStack(spacing: 10) {
                        Button {
                            if let text = UIPasteboard.general.string { link = text }
                        } label: {
                            Label("Pegar", systemImage: "doc.on.clipboard")
                        }
                        .buttonStyle(.wide(.gray))
                        Button {
                            guard let info = PairingInfo(link: link) else {
                                error = "Ese enlace no es válido. Cópialo otra vez desde la Mac."
                                return
                            }
                            pair(info)
                        } label: {
                            Label("Vincular", systemImage: "link")
                        }
                        .buttonStyle(.wide(.blue))
                    }
                    if let error {
                        Text(error).font(.footnote).foregroundStyle(Color.appRed)
                    }

                    Text("El código trae una llave secreta: todo lo que se mandan el iPhone y la Mac va cifrado con ella. No lo compartas.")
                        .font(.caption)
                        .foregroundStyle(Color.appMuted)
                        .padding(.top, 6)
                }
                .padding(18)
            }
            .background(Color.appBackground)
            .navigationTitle("Vincular Mac")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { dismiss() } } }
        }
    }

    private func pair(_ info: PairingInfo) {
        scanning = false
        store.pair(with: info)
        dismiss()
    }
}

/// Lector de códigos QR con la cámara (VisionKit).
struct QRScanner: UIViewControllerRepresentable {
    static var isAvailable: Bool {
        DataScannerViewController.isSupported && DataScannerViewController.isAvailable
    }

    var onFound: (String) -> Void

    func makeUIViewController(context: Context) -> DataScannerViewController {
        let scanner = DataScannerViewController(
            recognizedDataTypes: [.barcode(symbologies: [.qr])],
            qualityLevel: .balanced,
            isHighlightingEnabled: true
        )
        scanner.delegate = context.coordinator
        try? scanner.startScanning()
        return scanner
    }

    func updateUIViewController(_ uiViewController: DataScannerViewController, context: Context) {}

    static func dismantleUIViewController(_ uiViewController: DataScannerViewController, coordinator: Coordinator) {
        uiViewController.stopScanning()
    }

    func makeCoordinator() -> Coordinator { Coordinator(onFound: onFound) }

    final class Coordinator: NSObject, DataScannerViewControllerDelegate {
        let onFound: (String) -> Void
        private var done = false
        init(onFound: @escaping (String) -> Void) { self.onFound = onFound }

        func dataScanner(_ dataScanner: DataScannerViewController, didAdd addedItems: [RecognizedItem], allItems: [RecognizedItem]) {
            guard !done else { return }
            for item in addedItems {
                if case .barcode(let code) = item, let text = code.payloadStringValue, PairingInfo(link: text) != nil {
                    done = true
                    onFound(text)
                    return
                }
            }
        }
    }
}
