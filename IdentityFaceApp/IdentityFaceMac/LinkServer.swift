import Foundation
import Network

/// Anuncia la Mac en la red Wi-Fi (Bonjour) y acepta conexiones cifradas del iPhone.
final class LinkServer {
    private var listener: NWListener?
    private var channels: [LinkChannel] = []
    private var pairing: PairingInfo?
    private var restartTask: Task<Void, Never>?

    var onReady: ((LinkChannel) -> Void)?
    var onMessage: ((LinkMessage, LinkChannel) -> Void)?
    var onCountChange: ((Int) -> Void)?
    private(set) var listenerProblem: String?

    var connectedCount: Int { channels.filter { $0.state == .ready }.count }

    func start(pairing: PairingInfo) {
        stop()
        self.pairing = pairing
        do {
            let listener = try NWListener(using: LinkNetwork.parameters())
            listener.service = NWListener.Service(name: pairing.macID, type: LinkNetwork.serviceType)
            listener.newConnectionHandler = { [weak self] connection in
                MainActor.assumeIsolated { self?.accept(connection) }
            }
            listener.stateUpdateHandler = { [weak self] state in
                MainActor.assumeIsolated {
                    switch state {
                    case .ready: self?.listenerProblem = nil
                    case .failed(let error):
                        self?.listenerProblem = error.localizedDescription
                        self?.scheduleRestart()
                    default: break
                    }
                }
            }
            listener.start(queue: .main)
            self.listener = listener
        } catch {
            listenerProblem = error.localizedDescription
            scheduleRestart()
        }
    }

    func stop() {
        restartTask?.cancel()
        listener?.cancel()
        listener = nil
        channels.forEach { $0.close() }
        channels = []
        onCountChange?(0)
    }

    func broadcast(_ message: LinkMessage) {
        for channel in channels where channel.state == .ready {
            channel.send(message)
        }
    }

    private func accept(_ connection: NWConnection) {
        guard let pairing else { connection.cancel(); return }
        // Un límite simple para que nadie llene la Mac de conexiones.
        guard channels.count < 6 else { connection.cancel(); return }
        let channel = LinkChannel(connection: connection, key: pairing.key)
        channel.onReady = { [weak self, weak channel] in
            guard let self, let channel else { return }
            self.onCountChange?(self.connectedCount)
            self.onReady?(channel)
        }
        channel.onMessage = { [weak self, weak channel] message in
            guard let self, let channel else { return }
            self.onMessage?(message, channel)
        }
        channel.onClose = { [weak self, weak channel] _ in
            guard let self else { return }
            self.channels.removeAll { $0 === channel }
            self.onCountChange?(self.connectedCount)
        }
        channels.append(channel)
        channel.start()
    }

    private func scheduleRestart() {
        guard let pairing else { return }
        restartTask?.cancel()
        restartTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(5))
            guard !Task.isCancelled else { return }
            self?.start(pairing: pairing)
        }
    }
}
