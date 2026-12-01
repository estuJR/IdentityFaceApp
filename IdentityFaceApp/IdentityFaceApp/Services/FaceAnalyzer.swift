import UIKit

/// Resultado de comparar un rostro con los guardados.
struct FaceMatch {
    let person: Person?
    let distance: Float

    var isKnown: Bool { person != nil }
}

/// Puente entre las fotos del iPhone (UIImage) y el análisis compartido con la Mac (`FaceCore`).
enum FaceAnalyzer {
    static let defaultThreshold: Float = FaceCore.defaultThreshold

    nonisolated static func analyze(_ image: UIImage) async throws -> FaceSample {
        try await Task.detached(priority: .userInitiated) {
            // `resized` dibuja la imagen "derecha", así los píxeles coinciden con lo que se ve.
            guard let cgImage = image.resized(maxSide: 1600).cgImage else { throw FaceAnalyzerError.invalidImage }
            return try FaceCore.analyze(cgImage)
        }.value
    }

    /// Busca la persona más parecida entre las que tienen permiso de entrar.
    static func bestMatch(for sample: Data, among people: [Person], threshold: Float = defaultThreshold) -> FaceMatch {
        let result = FaceCore.bestMatch(for: sample, among: people.map(\.faceProfile), threshold: threshold)
        let person = result.profile.flatMap { p in people.first { $0.id == p.id } }
        return FaceMatch(person: person, distance: result.distance)
    }
}

extension Person {
    var faceProfile: FaceProfile {
        FaceProfile(id: id, name: name, role: role, canEnter: canEnter, featurePrints: featurePrints, printVersion: printVersion)
    }
}

extension UIImage {
    /// Redimensiona (y de paso normaliza la orientación) manteniendo la proporción.
    nonisolated func resized(maxSide: CGFloat) -> UIImage {
        let longest = max(size.width, size.height)
        let scale = longest > maxSide ? maxSide / longest : 1
        let target = CGSize(width: (size.width * scale).rounded(), height: (size.height * scale).rounded())
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        return UIGraphicsImageRenderer(size: target, format: format).image { _ in
            draw(in: CGRect(origin: .zero, size: target))
        }
    }
}
