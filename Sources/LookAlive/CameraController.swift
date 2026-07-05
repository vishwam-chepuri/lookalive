import Foundation
import AVFoundation
import CoreVideo
import CoreImage
import QuartzCore

/// Owns the AVCaptureSession and delivers throttled camera frames.
///
/// Frames are analyzed in memory and never retained or written to disk. The
/// session runs at a modest resolution and the delegate drops all but ~1 frame
/// per `frameInterval` seconds to keep CPU/battery use low.
final class CameraController: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate {
    private let session = AVCaptureSession()
    private let sessionQueue = DispatchQueue(label: "com.vishwam.LookAlive.session")
    private let videoQueue = DispatchQueue(label: "com.vishwam.LookAlive.video")
    private let output = AVCaptureVideoDataOutput()
    private var configured = false
    private var currentInput: AVCaptureDeviceInput?
    private var observers: [NSObjectProtocol] = []
    private var lastProcessed: CFTimeInterval = 0

    /// Called on a background queue with each processed frame's pixel buffer.
    /// The buffer must not be retained beyond the call.
    var onFrame: ((CVPixelBuffer) -> Void)?

    /// Called on the main queue if the session cannot be configured (e.g. no
    /// camera device present), so the engine can surface an error state.
    var onUnavailable: (() -> Void)?

    /// Called on a background queue with a rendered preview image, at ~12 fps,
    /// only while preview is active (the popover is open).
    var onPreviewFrame: ((CGImage) -> Void)?

    private let ciContext = CIContext(options: nil)
    private let previewLock = NSLock()
    private var _previewActive = false
    private var previewActive: Bool {
        get { previewLock.lock(); defer { previewLock.unlock() }; return _previewActive }
        set { previewLock.lock(); _previewActive = newValue; previewLock.unlock() }
    }
    private var lastPreview: CFTimeInterval = 0
    private let previewInterval: Double = 0.08   // ~12 fps preview

    /// Turn the live preview on/off. When on, the capture rate is raised for a
    /// smoother preview; when off, it drops back to the low processing rate.
    func setPreviewActive(_ active: Bool) {
        previewActive = active
        sessionQueue.async { [weak self] in
            guard let self, let device = self.currentInput?.device else { return }
            self.applyCaptureFps(active ? 15.0 : self.baseCaptureFps(), to: device)
        }
    }

    /// Minimum seconds between processed frames (software throttle). Written on the
    /// main thread and read on the video queue, so guarded by a lock.
    private let intervalLock = NSLock()
    private var _frameInterval: Double = 0.25
    var frameInterval: Double {
        get { intervalLock.lock(); defer { intervalLock.unlock() }; return _frameInterval }
        set { intervalLock.lock(); _frameInterval = newValue; intervalLock.unlock() }
    }

    static func authorizationStatus() -> AVAuthorizationStatus {
        AVCaptureDevice.authorizationStatus(for: .video)
    }

    static func requestAccess(_ completion: @escaping (Bool) -> Void) {
        AVCaptureDevice.requestAccess(for: .video) { granted in
            DispatchQueue.main.async { completion(granted) }
        }
    }

    /// Configure inputs/outputs once. Returns false if no camera is available.
    /// Must be called on `sessionQueue`.
    private func configureIfNeeded() -> Bool {
        if configured { return true }
        session.beginConfiguration()
        if session.canSetSessionPreset(.vga640x480) {
            session.sessionPreset = .vga640x480
        }
        guard let device = AVCaptureDevice.default(for: .video),
              let input = try? AVCaptureDeviceInput(device: device),
              session.canAddInput(input) else {
            session.commitConfiguration()
            return false
        }
        session.addInput(input)
        currentInput = input
        applyCaptureFps(previewActive ? 15.0 : baseCaptureFps(), to: device)
        output.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA]
        output.alwaysDiscardsLateVideoFrames = true
        output.setSampleBufferDelegate(self, queue: videoQueue)
        guard session.canAddOutput(output) else {
            // Roll back the input we just added, otherwise it permanently claims
            // the device and every later retry fails canAddInput.
            session.removeInput(input)
            currentInput = nil
            session.commitConfiguration()
            return false
        }
        session.addOutput(output)
        session.commitConfiguration()
        registerObservers(for: device)
        configured = true
        return true
    }

    /// The low capture rate used when no preview is showing (derived from the
    /// processing interval, ~4 fps by default).
    private func baseCaptureFps() -> Double {
        max(1.0, min(15.0, 1.0 / max(0.05, frameInterval)))
    }

    /// Cap the *capture* frame rate (not just the processing rate) to save power,
    /// clamped to the active format's supported range. Non-fatal on failure — the
    /// software throttle in `captureOutput` still limits processing. On sessionQueue.
    private func applyCaptureFps(_ fps: Double, to device: AVCaptureDevice) {
        guard let range = device.activeFormat.videoSupportedFrameRateRanges.first else { return }
        let clamped = min(max(fps, range.minFrameRate), range.maxFrameRate)
        do {
            try device.lockForConfiguration()
            let duration = CMTime(value: 1, timescale: Int32(clamped.rounded()))
            device.activeVideoMinFrameDuration = duration
            device.activeVideoMaxFrameDuration = duration
            device.unlockForConfiguration()
        } catch {
            // Leave the device at its default rate; processing is still throttled.
        }
    }

    func start() {
        sessionQueue.async { [weak self] in
            guard let self else { return }
            guard self.configureIfNeeded() else {
                DispatchQueue.main.async { self.onUnavailable?() }
                return
            }
            if !self.session.isRunning { self.session.startRunning() }
        }
    }

    func stop() {
        sessionQueue.async { [weak self] in
            guard let self else { return }
            if self.session.isRunning { self.session.stopRunning() }
        }
    }

    // MARK: - Runtime loss / recovery

    /// Observe mid-session camera loss so the engine can stop reporting a false
    /// "watching" state and (where possible) recover. Called on `sessionQueue`.
    private func registerObservers(for device: AVCaptureDevice) {
        removeObservers()
        let nc = NotificationCenter.default
        observers.append(nc.addObserver(forName: AVCaptureSession.runtimeErrorNotification,
                                        object: session, queue: nil) { [weak self] note in
            self?.handleRuntimeError(note)
        })
        observers.append(nc.addObserver(forName: AVCaptureDevice.wasDisconnectedNotification,
                                        object: device, queue: nil) { [weak self] _ in
            self?.handleDisconnect()
        })
    }

    private func removeObservers() {
        let nc = NotificationCenter.default
        observers.forEach { nc.removeObserver($0) }
        observers.removeAll()
    }

    /// Tear down inputs/outputs so a later start()/retry rebuilds against whatever
    /// camera is currently present. Must run on `sessionQueue`.
    private func teardownLocked() {
        removeObservers()
        if session.isRunning { session.stopRunning() }
        session.beginConfiguration()
        if let input = currentInput, session.inputs.contains(input) {
            session.removeInput(input)
        }
        if session.outputs.contains(output) {
            session.removeOutput(output)
        }
        session.commitConfiguration()
        currentInput = nil
        configured = false
    }

    private func handleRuntimeError(_ note: Notification) {
        // Treat any session runtime error as a loss: tear down and surface it so
        // the UI stops reporting "watching". Retry (or pause/resume) then rebuilds
        // against whatever camera is currently present.
        sessionQueue.async { [weak self] in
            guard let self else { return }
            self.teardownLocked()
            DispatchQueue.main.async { self.onUnavailable?() }
        }
    }

    private func handleDisconnect() {
        sessionQueue.async { [weak self] in
            guard let self else { return }
            self.teardownLocked()
            DispatchQueue.main.async { self.onUnavailable?() }
        }
    }

    deinit { removeObservers() }

    func captureOutput(_ output: AVCaptureOutput,
                       didOutput sampleBuffer: CMSampleBuffer,
                       from connection: AVCaptureConnection) {
        let now = CACurrentMediaTime()

        // Preview path (only while the popover is open): render at ~12 fps.
        if previewActive, now - lastPreview >= previewInterval,
           let cb = CMSampleBufferGetImageBuffer(sampleBuffer) {
            lastPreview = now
            let ci = CIImage(cvPixelBuffer: cb)
            if let cg = ciContext.createCGImage(ci, from: ci.extent) {
                onPreviewFrame?(cg)
            }
        }

        // Processing path (throttled to ~4 fps).
        guard now - lastProcessed >= frameInterval else { return }
        lastProcessed = now
        guard let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        onFrame?(pixelBuffer)
        // pixelBuffer is not retained past this call; nothing is stored or written.
    }
}
