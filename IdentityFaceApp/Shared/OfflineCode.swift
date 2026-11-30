import CryptoKit
import Foundation

/// Código de desbloqueo sin internet (como Google Authenticator / TOTP).
///
/// El iPhone y la Mac comparten la llave del código QR. Con ella, cada uno calcula
/// por su cuenta el mismo número de 6 dígitos, que cambia cada 30 segundos.
/// No hace falta que se comuniquen: el dueño lee el código en su iPhone y
/// se escribe en la pantalla de bloqueo de la Mac.
enum OfflineCode {
    static let period: TimeInterval = 30
    /// Ventanas de 30 s aceptadas antes/después (por si los relojes no están exactos).
    static let tolerance = 2

    /// Código para un momento dado.
    nonisolated static func code(pairingKey: Data, at date: Date = .now) -> String {
        code(pairingKey: pairingKey, counter: counter(for: date))
    }

    /// Segundos que le quedan al código actual.
    nonisolated static func secondsLeft(at date: Date = .now) -> Int {
        let elapsed = date.timeIntervalSince1970.truncatingRemainder(dividingBy: period)
        return max(1, Int(ceil(period - elapsed)))
    }

    /// ¿Es válido este código ahora (con margen de ±1 minuto)?
    nonisolated static func verify(_ input: String, pairingKey: Data, at date: Date = .now) -> Bool {
        let digits = input.filter(\.isNumber)
        guard digits.count == 6 else { return false }
        let now = counter(for: date)
        for offset in -tolerance...tolerance {
            let candidate = code(pairingKey: pairingKey, counter: UInt64(Int64(now) + Int64(offset)))
            // Comparación de tiempo constante.
            if zip(candidate.utf8, digits.utf8).reduce(0, { $0 | ($1.0 ^ $1.1) }) == 0 { return true }
        }
        return false
    }

    // MARK: - Privado

    nonisolated private static func counter(for date: Date) -> UInt64 {
        UInt64(max(0, date.timeIntervalSince1970) / period)
    }

    /// Llave propia para los códigos (derivada de la de vinculación, para no reusarla tal cual).
    nonisolated private static func codeKey(_ pairingKey: Data) -> SymmetricKey {
        HKDF<SHA256>.deriveKey(inputKeyMaterial: SymmetricKey(data: pairingKey),
                               info: Data("faceapp-unlock-code".utf8), outputByteCount: 32)
    }

    /// HOTP (RFC 4226) con HMAC-SHA256.
    nonisolated private static func code(pairingKey: Data, counter: UInt64) -> String {
        var big = counter.bigEndian
        let message = Data(bytes: &big, count: MemoryLayout<UInt64>.size)
        let mac = Array(HMAC<SHA256>.authenticationCode(for: message, using: codeKey(pairingKey)))
        let offset = Int(mac[mac.count - 1] & 0x0F)
        let value = (UInt32(mac[offset] & 0x7F) << 24)
            | (UInt32(mac[offset + 1]) << 16)
            | (UInt32(mac[offset + 2]) << 8)
            | UInt32(mac[offset + 3])
        return String(format: "%06u", value % 1_000_000)
    }
}
