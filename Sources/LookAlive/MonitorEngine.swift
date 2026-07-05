import Foundation
import Combine
import AVFoundation
import CoreGraphics
import QuartzCore
import LookAliveCore

/// Wires the pipeline together and publishes state for the UI:
/// camera → Vision → classify → smooth → time → notify + record stats.
///
/// Not marked `@MainActor` so the SPM `@main` entry point and AppKit delegate can
/// construct it without actor-hop friction; instead every mutation is confined to
/// the main queue by discipline (frames are dispatched to main in `start()`, and
/// all other entry points are already called from the main thread).
final class MonitorEngine: ObservableObject {
    // Published UI state
    @Published private(set) var state: AttentionState = .looking
    @Published private(set) var currentPose: HeadPose?
    @Published private(set) var faceDetected: Bool = false
    /// Live preview frame + normalized face rect (Vision coords), for the popover.
    @Published private(set) var previewImage: CGImage?
    @Published private(set) var faceBox: CGRect?
    @Published private(set) var notLookingElapsed: TimeInterval = 0
    @Published private(set) var cameraAuthorization: AVAuthorizationStatus = .notDetermined
    @Published private(set) var cameraUnavailable: Bool = false
    @Published private(set) var today: DailyStats
    @Published private(set) var isPaused: Bool

    let store: SettingsStore
    var verbose = false

    private let camera = CameraController()
    private let vision = VisionProcessor()
    private let notifier = Notifier()

    private var smoother: AttentionSmoother
    private var timer: NotLookingTimer
    private var lastTickMono: TimeInterval?
    private var lastStatsPersistMono: TimeInterval = 0
    private var started = false
    private var nagTimer: Timer?

    /// Frame-to-frame gap (seconds) treated as a discontinuity (sleep/outage).
    private static let gapSeconds: TimeInterval = 5

    /// True when the camera is actively watching (used by the UI indicator).
    var cameraActive: Bool { !isPaused && cameraAuthorization == .authorized && !cameraUnavailable }

    init(store: SettingsStore) {
        self.store = store
        let s = store.settings
        self.isPaused = s.isPaused
        self.smoother = AttentionSmoother(confirmFrames: s.confirmationFrames)
        self.timer = NotLookingTimer(thresholdSeconds: s.thresholdSeconds)
        self.today = DailyStats(dayKey: Self.currentDayKey())
        loadTodayStats()
    }

    // MARK: - Lifecycle

    func start() {
        guard !started else { return }
        started = true
        notifier.requestAuthorization()

        // Frame callback runs on the camera's video queue. Do the Vision work
        // there (off the main thread), then hop to the main queue to update state.
        camera.onFrame = { [weak self, vision] pixelBuffer in
            let reading = vision.process(pixelBuffer: pixelBuffer)
            DispatchQueue.main.async { self?.ingest(reading) }
        }
        camera.onUnavailable = { [weak self] in
            self?.cameraUnavailable = true
            self?.previewImage = nil
            self?.faceBox = nil
            self?.stopNag()
        }
        camera.onPreviewFrame = { [weak self] cgImage in
            DispatchQueue.main.async { self?.previewImage = cgImage }
        }

        cameraAuthorization = CameraController.authorizationStatus()
        if store.settings.isPaused {
            isPaused = true
            state = .paused
        } else {
            beginCapture()
        }
    }

    private func beginCapture() {
        let status = CameraController.authorizationStatus()
        cameraAuthorization = status
        cameraUnavailable = false
        switch status {
        case .authorized:
            camera.frameInterval = store.settings.frameIntervalSeconds
            camera.start()
        case .notDetermined:
            CameraController.requestAccess { [weak self] granted in
                guard let self else { return }
                self.cameraAuthorization = granted ? .authorized : .denied
                // Respect a pause the user may have toggled while the permission
                // prompt was still up — don't turn the camera on behind their back.
                guard granted, !self.isPaused else { return }
                self.camera.frameInterval = self.store.settings.frameIntervalSeconds
                self.camera.start()
            }
        case .denied, .restricted:
            break
        @unknown default:
            break
        }
    }

    // MARK: - Pause / resume

    func setPaused(_ paused: Bool) {
        isPaused = paused
        store.settings.isPaused = paused
        if paused {
            camera.stop()
            stopNag()
            timer.reset()
            lastTickMono = nil
            notLookingElapsed = 0
            currentPose = nil
            faceDetected = false
            faceBox = nil
            previewImage = nil
            cameraUnavailable = false   // moot while paused; avoids icon/popover disagreement
            state = .paused
        } else {
            smoother.reset(to: .looking)
            lastTickMono = nil
            state = .looking   // reflect resumed monitoring immediately, before the first frame
            beginCapture()
        }
    }

    func togglePause() { setPaused(!isPaused) }

    /// Re-attempt starting the camera after an "unavailable" failure
    /// (e.g. a camera was just connected).
    func retryCamera() {
        guard !isPaused else { return }
        beginCapture()
    }

    /// Persist today's stats immediately (called on app termination).
    func flush() {
        persistTodayStats()
    }

    /// Turn the live preview on/off (bound to the popover being open) so we only
    /// render frames — and raise the capture rate — while it's visible.
    func setPreviewActive(_ active: Bool) {
        camera.setPreviewActive(active)
        if !active { previewImage = nil }
    }

    #if DEBUG
    /// Inject mock state for offline UI rendering/screenshots (no camera needed).
    func applyRenderMock(state: AttentionState, pose: HeadPose?, box: CGRect?,
                         image: CGImage?, stats: DailyStats) {
        cameraAuthorization = .authorized
        self.state = state
        currentPose = pose
        faceBox = box
        previewImage = image
        today = stats
    }
    #endif

    // MARK: - Calibration

    /// Capture the current pose as the "looking straight ahead" center.
    func calibrateCenter() {
        guard !isPaused, let pose = currentPose else { return }
        // Clamp to the same range sanitize() enforces, so the live classifier and
        // the persisted value agree.
        store.settings.thresholds.yawOffsetDegrees = min(max(pose.yawDegrees, -45), 45)
        store.settings.thresholds.pitchOffsetDegrees = min(max(pose.pitchDegrees, -45), 45)
    }

    // MARK: - Core loop

    private func ingest(_ reading: FaceReading) {
        guard !isPaused else { return }
        // A frame arrived, so the camera is working again — clear any prior loss.
        if cameraUnavailable { cameraUnavailable = false }

        // Pull live settings each tick so slider changes take effect immediately.
        let s = store.settings
        smoother.confirmFrames = s.confirmationFrames
        timer.thresholdSeconds = s.thresholdSeconds
        camera.frameInterval = s.frameIntervalSeconds

        let monoNow = CACurrentMediaTime()
        let wallNow = Date().timeIntervalSince1970

        // A large gap between frames (system/display sleep, camera outage) must not
        // accrue phantom time or let a stale episode fire a false, inflated alert.
        let gap = lastTickMono.map { monoNow - $0 } ?? 0
        if gap >= Self.gapSeconds {
            timer.reset()
            smoother.reset(to: .looking)
        }

        let raw = classifyGaze(faceDetected: reading.faceDetected,
                               yaw: reading.yawDegrees, pitch: reading.pitchDegrees,
                               thresholds: s.thresholds)
        let stable = smoother.update(raw)

        rolloverDayIfNeeded()
        if gap > 0 && gap < Self.gapSeconds { today.addTime(stable, seconds: gap) }
        lastTickMono = monoNow

        for event in timer.update(isNotLooking: stable == .notLooking, monoNow: monoNow, wallNow: wallNow) {
            handle(event)
        }

        currentPose = reading.pose
        faceBox = reading.boundingBox
        faceDetected = reading.faceDetected
        state = AttentionState(stable)
        notLookingElapsed = timer.elapsed(now: monoNow)

        if monoNow - lastStatsPersistMono > 15 {
            persistTodayStats()
            lastStatsPersistMono = monoNow
        }

        if verbose { logVerbose(raw: raw, stable: stable, reading: reading) }
    }

    private func handle(_ event: NotLookingEvent) {
        switch event {
        case .started:
            break
        case .alert(let duration):
            today.addAlert()
            notifier.notify(
                title: "Look up 👀",
                body: "You've been looking away for \(formatDuration(duration)).",
                soundName: store.settings.soundEnabled ? store.settings.soundName : nil
            )
            startNag()   // keep sounding every few seconds until you look back
            persistTodayStats()
        case .ended(let start, let duration):
            stopNag()
            today.addEvent(NotLookingRecord(start: start, duration: duration))
            persistTodayStats()
        }
    }

    // MARK: - Repeating alert ("nag")

    private func startNag() {
        stopNag()
        guard store.settings.soundEnabled, store.settings.repeatAlert else { return }
        let interval = min(max(store.settings.repeatSeconds, 1), 60)
        let timer = Timer(timeInterval: interval, repeats: true) { [weak self] _ in
            guard let self else { return }
            let s = self.store.settings
            let stale = CACurrentMediaTime() - (self.lastTickMono ?? 0) > Self.gapSeconds
            // Stop if we've looked back / left / paused / disabled sound / lost frames.
            guard !self.isPaused, self.state == .notLooking, s.soundEnabled, s.repeatAlert, !stale else {
                self.stopNag()
                return
            }
            self.notifier.playSound(named: s.soundName)
        }
        RunLoop.main.add(timer, forMode: .common)
        nagTimer = timer
    }

    private func stopNag() {
        nagTimer?.invalidate()
        nagTimer = nil
    }

    /// Play the currently-selected alert sound once (for the settings preview).
    func previewAlertSound() {
        notifier.playSound(named: store.settings.soundName)
    }

    // MARK: - Stats persistence

    private static let statsKey = "dailyStats.v1"

    private func loadTodayStats() {
        if let data = UserDefaults.standard.data(forKey: Self.statsKey),
           let decoded = try? JSONDecoder().decode(DailyStats.self, from: data),
           decoded.dayKey == Self.currentDayKey() {
            today = decoded
        }
    }

    private func persistTodayStats() {
        if let data = try? JSONEncoder().encode(today) {
            UserDefaults.standard.set(data, forKey: Self.statsKey)
        }
    }

    private func rolloverDayIfNeeded() {
        let key = Self.currentDayKey()
        if today.dayKey != key {
            persistTodayStats()
            today = DailyStats(dayKey: key)
        }
    }

    private static let dayFormatter: DateFormatter = {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()

    private static func currentDayKey() -> String { dayFormatter.string(from: Date()) }

    private func logVerbose(raw: RawGaze, stable: RawGaze, reading: FaceReading) {
        let y = reading.pose.map { String(format: "%.1f", $0.yawDegrees) } ?? "--"
        let p = reading.pose.map { String(format: "%.1f", $0.pitchDegrees) } ?? "--"
        print(String(format: "[LookAlive] state=%@ (raw=%@) face=%@ yaw=%@ pitch=%@ notLooking=%.1fs",
                     stable.rawValue, raw.rawValue, reading.faceDetected ? "yes" : "no",
                     y, p, notLookingElapsed))
    }
}
