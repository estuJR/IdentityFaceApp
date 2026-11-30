import AVFoundation
import CoreImage

enum CameraError: LocalizedError {
    case denied, noCamera, noFrame

    var errorDescription: String? {
        switch self {
        case .denied: "FaceApp no tiene permiso para usar la cámara."
        case .noCamera: "No se encontró una cámara."
        case .noFrame: "La cámara no devolvió ninguna imagen."
        }
    }
}

/// Toma una foto con la cámara de la Mac (FaceTime HD).
final class CameraCapture {
    static var isAuthorized: Bool { AVCaptureDevice.authorizationStatus(for: .video) == .authorized }

    static func requestAccess() async -> Bool {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized: return true
        case .notDetermined: return await AVCaptureDevice.requestAccess(for: .video)
        default: return false
        }
    }

    private var busy = false

    /// Enciende la cámara, espera ~medio segundo a que ajuste la luz y devuelve un cuadro.
    func capture() async throws -> CGImage {
        guard await Self.requestAccess() else { throw CameraError.denied }
        guard !busy else { throw CameraError.noFrame }
        busy = true
        defer { busy = false }

        let discovery = AVCaptureDevice.DiscoverySession(deviceTypes: [.builtInWideAngleCamera, .external], mediaType: .video, position: .unspecified)
        guard let device = discovery.devices.first(where: { $0.deviceType == .builtInWideAngleCamera }) ?? discovery.devices.first ?? AVCaptureDevice.default(for: .video),
              let input = try? AVCaptureDeviceInput(device: device)
        else { throw CameraError.noCamera }

        let session = AVCaptureSession()
        session.sessionPreset = .high
        guard session.canAddInput(input) else { throw CameraError.noCamera }
        session.addInput(input)

        let output = AVCaptureVideoDataOutput()
        output.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA]
        output.alwaysDiscardsLateVideoFrames = true
        let grabber = FrameGrabber()
        let queue = DispatchQueue(label: "faceapp.camera")
        output.setSampleBufferDelegate(grabber, queue: queue)
        guard session.canAddOutput(output) else { throw CameraError.noCamera }
        session.addOutput(output)

        await Task.detached { session.startRunning() }.value
        defer { Task.detached { session.stopRunning() } }

        let timeout = Task {
            try? await Task.sleep(for: .seconds(6))
            grabber.fail(CameraError.noFrame)
        }
        defer { timeout.cancel() }
        return try await grabber.wait()
    }
}

/// Recibe los cuadros de la cámara en otro hilo y entrega uno cuando la imagen ya se estabilizó.
nonisolated final class FrameGrabber: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate, @unchecked Sendable {
    private let lock = NSLock()
    private var frames = 0
    private var finished = false
    private var continuation: CheckedContinuation<CGImage, Error>?
    private let context = CIContext()
    /// Cuadros que se descartan mientras la cámara ajusta exposición y balance de blancos.
    private let warmupFrames = 15

    func wait() async throws -> CGImage {
        try await withCheckedThrowingContinuation { c in
            lock.lock()
            if finished {
                lock.unlock()
                c.resume(throwing: CameraError.noFrame)
                return
            }
            continuation = c
            lock.unlock()
        }
    }

    func fail(_ error: Error) {
        lock.lock()
        let c = continuation
        continuation = nil
        finished = true
        lock.unlock()
        c?.resume(throwing: error)
    }

    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        lock.lock()
        frames += 1
        guard frames >= warmupFrames, let c = continuation, !finished else {
            lock.unlock()
            return
        }
        continuation = nil
        finished = true
        lock.unlock()

        guard let buffer = CMSampleBufferGetImageBuffer(sampleBuffer) else {
            c.resume(throwing: CameraError.noFrame)
            return
        }
        let image = CIImage(cvPixelBuffer: buffer)
        if let cg = context.createCGImage(image, from: image.extent) {
            c.resume(returning: cg)
        } else {
            c.resume(throwing: CameraError.noFrame)
        }
    }
}
