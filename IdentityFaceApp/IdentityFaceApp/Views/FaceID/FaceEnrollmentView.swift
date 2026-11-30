import AVFoundation
import CoreImage
import SwiftUI
import Vision

/// Registro de rostro estilo Face ID: círculo con la cámara en vivo y un anillo
/// que se llena mientras mueves la cabeza. Guarda la cara desde varios ángulos.
struct FaceEnrollmentView: View {
    let personName: String
    var onComplete: (_ prints: [Data], _ thumbnail: Data?) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var engine = FaceScanEngine()
    @State private var covered: Set<Int> = []
    @State private var samples = 0
    @State private var hint = "Coloca tu cara dentro del círculo"
    @State private var phase: Phase = .intro
    @State private var cameraProblem: String?

    enum Phase { case intro, scanning, done }

    private let ringRadius: CGFloat = 150

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            VStack(spacing: 24) {
                HStack {
                    Button("Cancelar") {
                        engine.stop()
                        dismiss()
                    }
                    .foregroundStyle(Color.appBlue)
                    Spacer()
                }
                .padding(.horizontal, 20)

                Spacer(minLength: 0)

                ZStack {
                    if cameraProblem == nil {
                        CameraPreview(session: engine.session)
                            .frame(width: ringRadius * 2 - 44, height: ringRadius * 2 - 44)
                            .clipShape(Circle())
                            .opacity(phase == .done ? 0.25 : 1)
                    } else {
                        Circle().fill(Color.appCard).frame(width: ringRadius * 2 - 44)
                        Image(systemName: "video.slash").font(.system(size: 40)).foregroundStyle(Color.appMuted)
                    }

                    ForEach(0..<FaceScanEngine.ticks, id: \.self) { i in
                        let on = covered.contains(i) || phase == .done
                        Capsule()
                            .fill(on ? Color.appGreen : Color.white.opacity(0.25))
                            .frame(width: 3.5, height: on ? 24 : 14)
                            .offset(y: -ringRadius + (on ? 12 : 7))
                            .rotationEffect(.degrees(90 - Double(i) / Double(FaceScanEngine.ticks) * 360))
                            .animation(.easeOut(duration: 0.25), value: on)
                    }

                    if phase == .done {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 84))
                            .foregroundStyle(Color.appGreen)
                            .transition(.scale.combined(with: .opacity))
                    }
                }
                .frame(width: ringRadius * 2, height: ringRadius * 2)

                VStack(spacing: 8) {
                    Text(title)
                        .font(.title2.bold())
                        .multilineTextAlignment(.center)
                    Text(cameraProblem ?? subtitle)
                        .font(.body)
                        .foregroundStyle(cameraProblem == nil ? Color.appMuted : Color.appAmber)
                        .multilineTextAlignment(.center)
                        .frame(minHeight: 44, alignment: .top)
                }
                .padding(.horizontal, 32)
                .foregroundStyle(.white)

                Spacer(minLength: 0)

                Group {
                    switch phase {
                    case .intro:
                        Button("Empezar") { startScan() }
                            .buttonStyle(.wide(.blue))
                            .disabled(cameraProblem != nil)
                    case .scanning:
                        Color.clear.frame(height: 50)
                    case .done:
                        Button("Listo") { dismiss() }
                            .buttonStyle(.wide(.blue))
                    }
                }
                .padding(.horizontal, 24)
                .padding(.bottom, 12)
            }
        }
        .preferredColorScheme(.dark)
        .sensoryFeedback(.selection, trigger: samples)
        .sensoryFeedback(.success, trigger: phase == .done)
        .task { await prepare() }
        .onDisappear { engine.stop() }
    }

    private var title: String {
        switch phase {
        case .intro: "Configurar el rostro de \(personName)"
        case .scanning: "Mueve la cabeza lentamente"
        case .done: "Rostro configurado"
        }
    }

    private var subtitle: String {
        switch phase {
        case .intro: "Ponte frente al iPhone con buena luz y sin lentes de sol."
        case .scanning: hint
        case .done: "Tu Mac ya puede reconocer a \(personName). Se guardaron \(samples) ángulos de la cara."
        }
    }

    private func prepare() async {
        guard AVCaptureDevice.default(for: .video) != nil else {
            cameraProblem = "Este dispositivo no tiene cámara. Hazlo desde tu iPhone."
            return
        }
        let allowed: Bool
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized: allowed = true
        case .notDetermined: allowed = await AVCaptureDevice.requestAccess(for: .video)
        default: allowed = false
        }
        guard allowed else {
            cameraProblem = "FaceApp no tiene permiso de cámara. Actívalo en Ajustes → FaceApp → Cámara."
            return
        }
        do {
            try engine.configure()
            engine.onUpdate = { update in
                covered = update.covered
                samples = update.samples
                hint = update.hint
                if update.finished, phase != .done {
                    withAnimation(.spring) { phase = .done }
                    engine.stop()
                    onComplete(update.prints, update.thumbnail)
                }
            }
            engine.startPreview()
        } catch {
            cameraProblem = error.localizedDescription
        }
    }

    private func startScan() {
        phase = .scanning
        engine.beginScanning()
    }
}

// MARK: - Vista previa de la cámara

struct CameraPreview: UIViewRepresentable {
    let session: AVCaptureSession

    final class PreviewView: UIView {
        override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
        var previewLayer: AVCaptureVideoPreviewLayer { layer as! AVCaptureVideoPreviewLayer }
    }

    func makeUIView(context: Context) -> PreviewView {
        let view = PreviewView()
        view.previewLayer.session = session
        view.previewLayer.videoGravity = .resizeAspectFill
        return view
    }

    func updateUIView(_ uiView: PreviewView, context: Context) {}
}

// MARK: - Motor del escaneo

struct ScanUpdate: Sendable {
    var covered: Set<Int>
    var samples: Int
    var hint: String
    var finished: Bool
    var prints: [Data]
    var thumbnail: Data?
}

/// Lee la cámara frontal, calcula hacia dónde gira la cabeza (Vision: yaw y pitch)
/// y guarda una huella del rostro por cada zona nueva del círculo.
nonisolated final class FaceScanEngine: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate, @unchecked Sendable {
    static let ticks = 60
    /// Zonas del círculo donde se guarda una huella (además del centro).
    private static let sectors = 8

    let session = AVCaptureSession()
    private let queue = DispatchQueue(label: "faceapp.enroll")
    private let lock = NSLock()
    private let ciContext = CIContext()

    private var scanning = false
    private var finished = false
    private var lastFrame = Date.distantPast
    private var covered = Set<Int>()
    private var sampledSectors = Set<Int>()
    private var prints: [Data] = []
    private var thumbnail: Data?
    private var configured = false

    /// Se llama en el hilo principal.
    var onUpdate: (@MainActor (ScanUpdate) -> Void)?

    enum SetupError: LocalizedError {
        case noCamera
        var errorDescription: String? { "No se pudo abrir la cámara frontal." }
    }

    func configure() throws {
        guard !configured else { return }
        let device = AVCaptureDevice.default(.builtInTrueDepthCamera, for: .video, position: .front)
            ?? AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .front)
        guard let device, let input = try? AVCaptureDeviceInput(device: device) else { throw SetupError.noCamera }

        session.beginConfiguration()
        session.sessionPreset = .hd1280x720
        guard session.canAddInput(input) else { session.commitConfiguration(); throw SetupError.noCamera }
        session.addInput(input)

        let output = AVCaptureVideoDataOutput()
        output.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA]
        output.alwaysDiscardsLateVideoFrames = true
        output.setSampleBufferDelegate(self, queue: queue)
        guard session.canAddOutput(output) else { session.commitConfiguration(); throw SetupError.noCamera }
        session.addOutput(output)
        if let connection = output.connection(with: .video) {
            if connection.isVideoRotationAngleSupported(90) { connection.videoRotationAngle = 90 }
            if connection.isVideoMirroringSupported {
                connection.automaticallyAdjustsVideoMirroring = false
                connection.isVideoMirrored = true
            }
        }
        session.commitConfiguration()
        configured = true
    }

    func startPreview() {
        queue.async { [self] in
            if !session.isRunning { session.startRunning() }
        }
    }

    func beginScanning() {
        lock.lock()
        scanning = true
        lock.unlock()
    }

    func stop() {
        lock.lock()
        scanning = false
        lock.unlock()
        queue.async { [self] in
            if session.isRunning { session.stopRunning() }
        }
    }

    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        lock.lock()
        let active = scanning && !finished
        let now = Date()
        let tooSoon = now.timeIntervalSince(lastFrame) < 0.1
        if active && !tooSoon { lastFrame = now }
        lock.unlock()
        guard active, !tooSoon, let buffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }

        let request = VNDetectFaceRectanglesRequest()
        request.revision = VNDetectFaceRectanglesRequestRevision3
        try? VNImageRequestHandler(cvPixelBuffer: buffer, orientation: .up, options: [:]).perform([request])
        let faces = request.results ?? []

        guard let face = faces.first else { return send(hint: "No veo tu cara. Colócala dentro del círculo.") }
        guard faces.count == 1 else { return send(hint: "Solo debe haber una persona frente a la cámara.") }
        guard face.boundingBox.width > 0.28 else { return send(hint: "Acércate un poco más.") }

        let yaw = face.yaw?.doubleValue ?? 0
        let pitch = face.pitch?.doubleValue ?? 0
        // Vista en espejo: girar a la derecha llena el lado derecho del círculo.
        let x = -yaw
        let y = -pitch
        let magnitude = hypot(x, y)

        var newSector: Int?
        lock.lock()
        if magnitude < 0.1 {
            if !sampledSectors.contains(-1) { newSector = -1 }
        } else {
            var angle = atan2(y, x)
            if angle < 0 { angle += 2 * .pi }
            if magnitude > 0.14 {
                let tick = Int(angle / (2 * .pi) * Double(Self.ticks)) % Self.ticks
                for d in -3...3 { covered.insert((tick + d + Self.ticks) % Self.ticks) }
            }
            let sector = Int(angle / (2 * .pi) * Double(Self.sectors)) % Self.sectors
            if magnitude > 0.18 && !sampledSectors.contains(sector) { newSector = sector }
        }
        lock.unlock()

        if let sector = newSector, let sample = analyze(buffer) {
            lock.lock()
            sampledSectors.insert(sector)
            prints.append(sample.featurePrint)
            if sector == -1 || thumbnail == nil { thumbnail = sample.thumbnail }
            lock.unlock()
        }

        lock.lock()
        let coverage = Double(covered.count) / Double(Self.ticks)
        let done = coverage >= 0.92 && prints.count >= 5 && sampledSectors.contains(-1)
        if done { finished = true }
        lock.unlock()

        let hint: String
        if !sampledSectors.contains(-1) {
            hint = "Mira de frente al iPhone un momento."
        } else if coverage < 0.5 {
            hint = "Mueve la cabeza en círculo, despacio."
        } else {
            hint = "Sigue moviendo la cabeza para completar el círculo."
        }
        send(hint: hint)
    }

    private func analyze(_ buffer: CVPixelBuffer) -> FaceSample? {
        let image = CIImage(cvPixelBuffer: buffer)
        guard let cg = ciContext.createCGImage(image, from: image.extent) else { return nil }
        return try? FaceCore.analyze(cg)
    }

    private func send(hint: String) {
        lock.lock()
        let update = ScanUpdate(covered: covered, samples: prints.count, hint: hint, finished: finished,
                                prints: finished ? prints : [], thumbnail: finished ? thumbnail : nil)
        lock.unlock()
        DispatchQueue.main.async { [weak self] in
            MainActor.assumeIsolated { self?.onUpdate?(update) }
        }
    }
}
