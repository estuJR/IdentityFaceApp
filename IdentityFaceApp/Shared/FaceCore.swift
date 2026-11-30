import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers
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

/// Análisis biométrico con Vision, igual en el iPhone y en la Mac:
/// 1. detecta que haya exactamente un rostro,
/// 2. lo recorta,
/// 3. genera su "feature print" (vector de números que describe la cara),
/// 4. compara distancias contra los rostros guardados (menor distancia = más parecido).
enum FaceCore {
    /// Distancia por defecto debajo de la cual se considera la misma persona.
    nonisolated static let defaultThreshold: Float = 0.55

    /// `allowMultiple`: en la Mac se analiza la cara más grande aunque haya más gente detrás.
    nonisolated static func analyze(_ cgImage: CGImage, allowMultiple: Bool = false) throws -> FaceSample {
        let faceRequest = VNDetectFaceRectanglesRequest()
        try VNImageRequestHandler(cgImage: cgImage, options: [:]).perform([faceRequest])
        let faces = faceRequest.results ?? []
        guard !faces.isEmpty else { throw FaceAnalyzerError.noFace }
        if faces.count > 1 && !allowMultiple { throw FaceAnalyzerError.multipleFaces(faces.count) }
        let face = faces.max { $0.boundingBox.width * $0.boundingBox.height < $1.boundingBox.width * $1.boundingBox.height }!

        let crop = cropRect(for: face.boundingBox, width: cgImage.width, height: cgImage.height)
        guard let faceImage = cgImage.cropping(to: crop) else { throw FaceAnalyzerError.invalidImage }

        let printRequest = VNGenerateImageFeaturePrintRequest()
        try VNImageRequestHandler(cgImage: faceImage, options: [:]).perform([printRequest])
        guard let observation = printRequest.results?.first,
              let data = try? NSKeyedArchiver.archivedData(withRootObject: observation, requiringSecureCoding: true)
        else { throw FaceAnalyzerError.featurePrintFailed }

        let thumb = jpeg(resized(faceImage, maxSide: 240)) ?? Data()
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

    /// La persona con permiso de entrar más parecida a la huella. `profile` es nil si nadie pasa el límite.
    nonisolated static func bestMatch(for sample: Data, among profiles: [FaceProfile], threshold: Float) -> (profile: FaceProfile?, distance: Float) {
        var best: (FaceProfile, Float)?
        for profile in profiles where profile.canEnter {
            for print in profile.featurePrints {
                guard let d = distance(sample, print) else { continue }
                if best == nil || d < best!.1 { best = (profile, d) }
            }
        }
        guard let best else { return (nil, .infinity) }
        return (best.1 <= threshold ? best.0 : nil, best.1)
    }

    // MARK: - Imágenes (sin UIKit ni AppKit, sirve en las dos plataformas)

    nonisolated static func jpeg(_ image: CGImage, quality: Double = 0.8) -> Data? {
        let data = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(dest, image, [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary)
        guard CGImageDestinationFinalize(dest) else { return nil }
        return data as Data
    }

    nonisolated static func resized(_ image: CGImage, maxSide: Int) -> CGImage {
        let longest = max(image.width, image.height)
        guard longest > maxSide else { return image }
        let scale = Double(maxSide) / Double(longest)
        let w = Int(Double(image.width) * scale), h = Int(Double(image.height) * scale)
        guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return image }
        ctx.interpolationQuality = .high
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        return ctx.makeImage() ?? image
    }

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
}
