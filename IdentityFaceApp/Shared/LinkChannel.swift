import CryptoKit
import Foundation
import Network

enum LinkNetwork {
    /// Servicio Bonjour con el que la Mac se anuncia en la red Wi-Fi.
    static let serviceType = "_identityface._tcp"

    /// TCP + WebSocket (para separar los mensajes). El contenido va cifrado aparte.
    static func parameters() -> NWParameters {
        let params = NWParameters.tcp
        let ws = NWProtocolWebSocket.Options()
        ws.autoReplyPing = true
        ws.maximumMessageSize = 16 * 1024 * 1024
        params.defaultProtocolStack.applicationProtocols.insert(ws, at: 0)
        params.includePeerToPeer = true
        return params
    }
}

/// Lo que viaja cifrado dentro de cada mensaje.
private struct Envelope: Codable {
    /// Reto que mandó el otro lado al conectarse: evita que se reenvíen mensajes de otra conexión.
    var session: Data
    /// Número creciente: evita que se repita un mensaje dentro de la misma conexión.
    var counter: UInt64
    var message: LinkMessage
}

/// Conexión cifrada entre el iPhone y la Mac.
///
/// 1. Al conectarse, cada lado manda un reto aleatorio de 32 bytes.
/// 2. Después, cada mensaje va cifrado con ChaCha20-Poly1305 usando la llave del código QR,
///    e incluye el reto del otro lado y un contador. Si algo no cuadra, se corta la conexión.
final class LinkChannel {
    enum State { case connecting, ready, closed }

    private let connection: NWConnection
    private let key: SymmetricKey
    private let myChallenge: Data
    private var peerChallenge: Data?
    private var sendCounter: UInt64 = 0
    private var lastReceived: UInt64 = 0
    private var outbox: [LinkMessage] = []

    private(set) var state: State = .connecting
    var onReady: (() -> Void)?
    var onMessage: ((LinkMessage) -> Void)?
    var onClose: ((String?) -> Void)?

    init(connection: NWConnection, key: Data) {
        self.connection = connection
        self.key = SymmetricKey(data: key)
        self.myChallenge = Data((0..<32).map { _ in UInt8.random(in: .min ... .max) })
    }

    func start() {
        connection.stateUpdateHandler = { [weak self] newState in
            MainActor.assumeIsolated { self?.handle(newState) }
        }
        connection.start(queue: .main)
    }

    func send(_ message: LinkMessage) {
        guard state != .closed else { return }
        guard let peerChallenge else {
            outbox.append(message)
            return
        }
        sendCounter += 1
        do {
            let plain = try JSONEncoder().encode(Envelope(session: peerChallenge, counter: sendCounter, message: message))
            let sealed = try ChaChaPoly.seal(plain, using: key).combined
            sendFrame(sealed)
        } catch {
            close("No se pudo cifrar el mensaje.")
        }
    }

    func close(_ reason: String? = nil) {
        guard state != .closed else { return }
        state = .closed
        connection.cancel()
        onClose?(reason)
    }

    // MARK: - Privado

    private func handle(_ newState: NWConnection.State) {
        switch newState {
        case .ready:
            sendFrame(myChallenge)
            receive()
        case .failed(let error):
            close(error.localizedDescription)
        case .waiting(let error):
            close(error.localizedDescription)
        case .cancelled:
            close(nil)
        default:
            break
        }
    }

    private func sendFrame(_ data: Data) {
        let meta = NWProtocolWebSocket.Metadata(opcode: .binary)
        let context = NWConnection.ContentContext(identifier: "frame", metadata: [meta])
        connection.send(content: data, contentContext: context, isComplete: true, completion: .contentProcessed { [weak self] error in
            guard let error else { return }
            MainActor.assumeIsolated { self?.close(error.localizedDescription) }
        })
    }

    private func receive() {
        connection.receiveMessage { [weak self] data, _, _, error in
            MainActor.assumeIsolated {
                guard let self, self.state != .closed else { return }
                if let data, !data.isEmpty { self.process(data) }
                if let error {
                    self.close(error.localizedDescription)
                } else if self.state != .closed {
                    self.receive()
                }
            }
        }
    }

    private func process(_ data: Data) {
        guard peerChallenge != nil else {
            guard data.count == 32 else { close("Saludo inválido."); return }
            peerChallenge = data
            state = .ready
            onReady?()
            let pending = outbox
            outbox = []
            pending.forEach(send)
            return
        }
        guard let box = try? ChaChaPoly.SealedBox(combined: data),
              let plain = try? ChaChaPoly.open(box, using: key),
              let envelope = try? JSONDecoder().decode(Envelope.self, from: plain),
              envelope.session == myChallenge,
              envelope.counter > lastReceived
        else {
            close("Mensaje no autorizado: el código de vinculación no coincide.")
            return
        }
        lastReceived = envelope.counter
        onMessage?(envelope.message)
    }
}
