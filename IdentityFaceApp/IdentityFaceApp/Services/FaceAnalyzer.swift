import UIKit
import Vision

enum FaceAnalyzerError: LocalizedError {
    case invalidImage
    case noFace
    case multipleFaces(Int)
    case featurePrintFailed

    var errorDescription: String? {
        switch self {
        case .invalidImage: "No se pudo leer la imagen."
        case .noFace: "No se encontró ningún rostro en la foto."
        case .multipleFaces(let n): "Hay \(n) rostros en la foto. Usa una foto con una sola persona."
        case .featurePrintFailed: "No se pudo analizar el rostro."
        }
    }
}

/// Resultado de analizar una foto: la huella del rostro y una miniatura recortada.
struct FaceSample: Sendable {
    let featurePrint: Data
    let thumbnail: Data
}

/// Resultado de comparar un rostro con los guardados.
struct FaceMatch {
    let person: Person?
    let distance: Float

    var isKnown: Bool { person != nil }
}

/// Análisis biométrico en el dispositivo con Vision:
/// 1. detecta que haya exactamente un rostro,
/// 2. lo recorta,
/// 3. genera su "feature print" (vector que describe la imagen),
/// 4. compara distancias contra los rostros guardados.
///
/// La Mac usará este mismo código para analizar la foto que toma al iniciar sesión.
enum FaceAnalyzer {
    /// Distancia por defecto debajo de la cual se considera la misma persona.
    static let defaultThreshold: Float = 0.55

    nonisolated static func analyze(_ image: UIImage) async throws -> FaceSample {
        try await Task.detached(priority: .userInitiated) {
            try analyzeSync(image)
        }.value
    }

    nonisolated static func analyzeSync(_ image: UIImage) throws -> FaceSample {
        guard let cgImage = normalized(image).cgImage else { throw FaceAnalyzerError.invalidImage }

        let faceRequest = VNDetectFaceRectanglesRequest()
        try VNImageRequestHandler(cgImage: cgImage, options: [:]).perform([faceRequest])
        let faces = faceRequest.results ?? []
        guard !faces.isEmpty else { throw FaceAnalyzerError.noFace }
        guard faces.count == 1, let face = faces.first else { throw FaceAnalyzerError.multipleFaces(faces.count) }

        let crop = cropRect(for: face.boundingBox, width: cgImage.width, height: cgImage.height)
        guard let faceImage = cgImage.cropping(to: crop) else { throw FaceAnalyzerError.invalidImage }

        let printRequest = VNGenerateImageFeaturePrintRequest()
        try VNImageRequestHandler(cgImage: faceImage, options: [:]).perform([printRequest])
        guard let observation = printRequest.results?.first,
              let data = try? NSKeyedArchiver.archivedData(withRootObject: observation, requiringSecureCoding: true)
        else { throw FaceAnalyzerError.featurePrintFailed }

        let thumb = UIImage(cgImage: faceImage).resized(maxSide: 240).jpegData(compressionQuality: 0.8) ?? Data()
        return FaceSample(featurePrint: data, thumbnail: thumb)
    }

    /// Distancia entre dos huellas (0 = idénticas). `nil` si no se pueden comparar.
    nonisolated static func distance(_ a: Data, _ b: Data) -> Float? {
        guard let pa = unarchive(a), let pb = unarchive(b) else { return nil }
        var d: Float = 0
        do {
            try pa.computeDistance(&d, to: pb)
            return d
        } catch {
            return nil
        }
    }

    /// Busca la persona más parecida entre las que tienen permiso de entrar.
    static func bestMatch(for sample: Data, among people: [Person], threshold: Float = defaultThreshold) -> FaceMatch {
        var best: (Person, Float)?
        for person in people where person.canEnter {
            for print in person.featurePrints {
                guard let d = distance(sample, print) else { continue }
                if best == nil || d < best!.1 { best = (person, d) }
            }
        }
        guard let best else { return FaceMatch(person: nil, distance: .infinity) }
        return FaceMatch(person: best.1 <= threshold ? best.0 : nil, distance: best.1)
    }

    // MARK: - Ayudantes

    nonisolated private static func unarchive(_ data: Data) -> VNFeaturePrintObservation? {
        try? NSKeyedUnarchiver.unarchivedObject(ofClass: VNFeaturePrintObservation.self, from: data)
    }

    /// Convierte el rectángulo normalizado de Vision (origen abajo-izquierda) a píxeles,
    /// agrandándolo un 25 % para incluir todo el rostro.
    nonisolated private static func cropRect(for box: CGRect, width: Int, height: Int) -> CGRect {
        let w = CGFloat(width), h = CGFloat(height)
        var rect = CGRect(x: box.minX * w, y: (1 - box.maxY) * h, width: box.width * w, height: box.height * h)
        rect = rect.insetBy(dx: -rect.width * 0.25, dy: -rect.height * 0.25)
        return rect.intersection(CGRect(x: 0, y: 0, width: w, height: h)).integral
    }

    /// Dibuja la imagen con orientación "arriba" para que los píxeles coincidan con lo que se ve.
    nonisolated private static func normalized(_ image: UIImage) -> UIImage {
        image.resized(maxSide: 1600)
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
