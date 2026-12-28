@preconcurrency import AVFoundation
import CoreImage
import SwiftUI

final class FinderFeed: ObservableObject {
    @Published fileprivate(set) var frame: CGImage?
}

final class Camera: NSObject, ObservableObject, AVCaptureVideoDataOutputSampleBufferDelegate,
                    AVCapturePhotoCaptureDelegate, @unchecked Sendable {
    enum Status { case idle, ready, denied, unavailable }
    struct Exposure {
        let image: UIImage
        let data: Data?
    }
    struct Recipe: Equatable {
        let filmID: Int
        let requested: Edit
        let applied: Edit
    }

    @Published private(set) var displayed: Recipe?
    @Published private(set) var status: Status = .idle
    @Published private(set) var previewAspect: CGFloat = 0.75
    @Published private(set) var front = false
    @Published private(set) var canFlip = false
    @Published private(set) var canFlash = false
    let feed = FinderFeed()

    private let session = AVCaptureSession()
    private let queue = DispatchQueue(label: "oneroll.camera", qos: .userInitiated)
    private let photos = AVCapturePhotoOutput()
    private let video = AVCaptureVideoDataOutput()
    private var input: AVCaptureDeviceInput?
    private var wanted = false
    private var film: Film?
    private var requested = Edit()
    private var applied = Edit()
    private var sample: UIImage?
    private var samplePending = false
    private var lastFrame: CFAbsoluteTime = 0
    private var rendering = false
    private var taking: CheckedContinuation<Exposure?, Never>?
    private var captureID: Int64?

    override init() {
        super.init()
        let notifications = NotificationCenter.default
        notifications.addObserver(self, selector: #selector(interrupted(_:)),
                                  name: AVCaptureSession.wasInterruptedNotification, object: session)
        notifications.addObserver(self, selector: #selector(interrupted(_:)),
                                  name: AVCaptureSession.runtimeErrorNotification, object: session)
        notifications.addObserver(self, selector: #selector(resumed(_:)),
                                  name: AVCaptureSession.interruptionEndedNotification, object: session)
    }

    @objc private func interrupted(_ notification: Notification) {
        queue.async {
            if self.wanted && self.sample == nil { self.report(.unavailable) }
        }
    }

    @objc private func resumed(_ notification: Notification) {
        queue.async {
            if self.wanted && self.sample == nil { self.run() }
        }
    }

    func start(film: Film, edit: Edit, sample: UIImage?) {
        queue.async {
            self.wanted = true
            self.film = film
            self.requested = edit
            self.applied = edit
            self.sample = sample
            if sample != nil {
                self.refreshSample()
                return
            }
            switch AVCaptureDevice.authorizationStatus(for: .video) {
            case .authorized: self.run()
            case .notDetermined:
                AVCaptureDevice.requestAccess(for: .video) { granted in
                    self.queue.async {
                        guard self.wanted else { return }
                        if granted { self.run() } else { self.report(.denied) }
                    }
                }
            default: self.report(.denied)
            }
        }
    }

    func stop() {
        queue.async {
            self.wanted = false
            self.sample = nil
            if self.session.isRunning { self.session.stopRunning() }
            self.report(.idle)
        }
    }

    private func report(_ value: Status) {
        let position = input?.device.position ?? .back
        let flash = value == .ready && sample == nil && photos.supportedFlashModes.contains(.on)
        let other: AVCaptureDevice.Position = position == .back ? .front : .back
        let flip = value == .ready && sample == nil && input != nil &&
            AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: other) != nil
        DispatchQueue.main.async {
            self.status = value
            self.front = position == .front
            self.canFlip = flip
            self.canFlash = flash
            if value != .ready {
                self.feed.frame = nil
                self.displayed = nil
            }
        }
    }

    private func run() {
        guard wanted else { return }
        if input == nil || photos.connection(with: .video) == nil || video.connection(with: .video) == nil {
            guard configure(.back) || configure(.front) else { report(.unavailable); return }
        }
        if !session.isRunning { session.startRunning() }
        setBias()
        report(session.isRunning && !session.isInterrupted ? .ready : .unavailable)
    }

    func flip() {
        queue.async {
            guard self.wanted, self.taking == nil, let current = self.input else { return }
            let next: AVCaptureDevice.Position = current.device.position == .back ? .front : .back
            self.report(.idle)
            _ = self.configure(next)
            self.run()
        }
    }

    private func configure(_ position: AVCaptureDevice.Position) -> Bool {
        guard let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: position),
              let replacement = try? AVCaptureDeviceInput(device: device) else { return false }
        session.beginConfiguration()
        defer { session.commitConfiguration() }
        if let old = input { session.removeInput(old) }
        guard session.canAddInput(replacement) else {
            if let old = input, session.canAddInput(old) { session.addInput(old) } else { input = nil }
            return false
        }
        session.addInput(replacement)
        input = replacement
        if session.canSetSessionPreset(.photo) { session.sessionPreset = .photo }
        if !session.outputs.contains(photos) {
            guard session.canAddOutput(photos) else { return false }
            session.addOutput(photos)
        }
        if !session.outputs.contains(video) {
            guard session.canAddOutput(video) else { return false }
            video.alwaysDiscardsLateVideoFrames = true
            video.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA]
            video.setSampleBufferDelegate(self, queue: queue)
            session.addOutput(video)
        }
        let outputs: [AVCaptureOutput] = [video, photos]
        for output in outputs {
            guard let connection = output.connection(with: .video) else { return false }
            if connection.isVideoRotationAngleSupported(90) { connection.videoRotationAngle = 90 }
            if connection.isVideoMirroringSupported {
                connection.automaticallyAdjustsVideoMirroring = false
                connection.isVideoMirrored = position == .front
            }
        }
        return true
    }

    func update(film: Film, edit: Edit) {
        queue.async {
            self.film = film
            let changedEV = self.requested.exposure != edit.exposure
            self.requested = edit
            guard self.wanted else { return }
            let residual = self.applied.exposure
            self.applied = edit
            if changedEV { self.setBias() } else { self.applied.exposure = residual }
            if self.sample != nil { self.refreshSample() }
        }
    }

    private func setBias() {
        let bias = requested.exposure
        applied.exposure = bias
        guard sample == nil, let device = input?.device else { return }
        let ev = max(device.minExposureTargetBias, min(Float(bias), device.maxExposureTargetBias))
        do {
            try device.lockForConfiguration()
            defer { device.unlockForConfiguration() }
            device.setExposureTargetBias(ev, completionHandler: nil)
            applied.exposure = bias - Double(ev)
        } catch {
            applied.exposure = min(2, max(-2, bias - Double(device.exposureTargetBias)))
        }
    }

    func focus(_ point: CGPoint) {
        queue.async {
            guard self.wanted, let device = self.input?.device, self.sample == nil else { return }
            let location = CGPoint(x: point.y, y: device.position == .front ? point.x : 1 - point.x)
            do {
                try device.lockForConfiguration()
                defer { device.unlockForConfiguration() }
                let mode: AVCaptureDevice.FocusMode = device.isFocusModeSupported(.continuousAutoFocus)
                    ? .continuousAutoFocus : .autoFocus
                if device.isFocusPointOfInterestSupported, device.isFocusModeSupported(mode) {
                    device.focusPointOfInterest = location
                    device.focusMode = mode
                }
                if device.isExposurePointOfInterestSupported, device.isExposureModeSupported(.continuousAutoExposure) {
                    device.exposurePointOfInterest = location
                    device.exposureMode = .continuousAutoExposure
                }
            } catch { return }
        }
    }

    func capture(flash: Bool, recipe: Recipe) async -> Exposure? {
        await withCheckedContinuation { continuation in
            queue.async {
                guard self.wanted, self.taking == nil, self.film?.id == recipe.filmID,
                      self.requested == recipe.requested, self.applied == recipe.applied else {
                    continuation.resume(returning: nil)
                    return
                }
                if let sample = self.sample {
                    continuation.resume(returning: Exposure(image: sample, data: nil))
                    return
                }
                guard self.session.isRunning, !self.session.isInterrupted,
                      let link = self.photos.connection(with: .video), link.isActive, link.isEnabled else {
                    continuation.resume(returning: nil)
                    return
                }
                let settings = AVCapturePhotoSettings()
                if flash && self.photos.supportedFlashModes.contains(.on) { settings.flashMode = .on }
                let id = settings.uniqueID
                self.taking = continuation
                self.captureID = id
                self.photos.capturePhoto(with: settings, delegate: self)
                self.queue.asyncAfter(deadline: .now() + 30) { [weak self] in
                    if self?.captureID == id { self?.finish(id, data: nil) }
                }
            }
        }
    }

    func photoOutput(_ output: AVCapturePhotoOutput, didFinishProcessingPhoto photo: AVCapturePhoto, error: Error?) {
        let data = error == nil ? photo.fileDataRepresentation() : nil
        finish(photo.resolvedSettings.uniqueID, data: data)
    }

    func photoOutput(_ output: AVCapturePhotoOutput, didFinishCaptureFor settings: AVCaptureResolvedPhotoSettings,
                     error: Error?) {
        if error != nil { finish(settings.uniqueID, data: nil) }
    }

    private func finish(_ id: Int64, data: Data?) {
        queue.async {
            guard self.captureID == id, let taking = self.taking else { return }
            self.taking = nil
            self.captureID = nil
            guard let data, let image = UIImage(data: data) else { taking.resume(returning: nil); return }
            taking.resume(returning: Exposure(image: image, data: data))
        }
    }

    private func refreshSample() {
        guard !samplePending else { return }
        samplePending = true
        queue.async {
            self.samplePending = false
            guard self.wanted, let sample = self.sample else { return }
            guard let input = CIImage(image: sample, options: [.applyOrientationProperty: true]) else {
                self.report(.unavailable)
                return
            }
            self.report(self.render(input) ? .ready : .unavailable)
        }
    }

    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer,
                       from connection: AVCaptureConnection) {
        let now = CFAbsoluteTimeGetCurrent()
        guard wanted, sample == nil, !rendering, now - lastFrame >= 1.0 / 25,
              let buffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        lastFrame = now
        autoreleasepool {
            if !render(CIImage(cvPixelBuffer: buffer)) { report(.unavailable) }
        }
    }

    private func render(_ original: CIImage) -> Bool {
        guard let film else { return false }
        let scale = min(1, 960 / max(original.extent.width, original.extent.height))
        let input = original.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        let recipe = Recipe(filmID: film.id, requested: requested, applied: applied)
        let frame = FilmEngine.preview(input, film: film, edit: recipe.applied)
        guard let cg = FilmEngine.context.createCGImage(frame, from: frame.extent) else { return false }
        rendering = true
        DispatchQueue.main.async {
            let aspect = CGFloat(cg.width) / CGFloat(cg.height)
            if self.previewAspect != aspect { self.previewAspect = aspect }
            self.feed.frame = cg
            if self.displayed != recipe { self.displayed = recipe }
            self.queue.async { self.rendering = false }
        }
        return true
    }
}
