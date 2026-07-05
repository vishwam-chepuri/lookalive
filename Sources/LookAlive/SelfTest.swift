import Foundation
import Vision
import CoreVideo
import LookAliveCore

/// Authoritative logic tests, runnable headlessly via `LookAlive --self-test`.
/// (XCTest isn't available with Command Line Tools, so this is our test harness.)
enum SelfTest {
    static func run() -> Bool {
        var ok = true
        func check(_ name: String, _ cond: Bool) {
            print("[selftest] \(cond ? "PASS" : "FAIL") - \(name)")
            if !cond { ok = false }
        }
        func hasAlert(_ events: [NotLookingEvent]) -> Bool {
            events.contains { if case .alert = $0 { return true } else { return false } }
        }
        func hasEnded(_ events: [NotLookingEvent]) -> Bool {
            events.contains { if case .ended = $0 { return true } else { return false } }
        }

        // classifier
        let t = GazeThresholds(yawDegrees: 20, pitchDegrees: 15)
        check("away when no face", classifyGaze(faceDetected: false, pose: nil, thresholds: t) == .away)
        check("looking straight", classifyGaze(faceDetected: true, pose: HeadPose(yawDegrees: 0, pitchDegrees: 0), thresholds: t) == .looking)
        check("notLooking big yaw", classifyGaze(faceDetected: true, pose: HeadPose(yawDegrees: 40, pitchDegrees: 0), thresholds: t) == .notLooking)
        check("notLooking big pitch", classifyGaze(faceDetected: true, pose: HeadPose(yawDegrees: 0, pitchDegrees: 30), thresholds: t) == .notLooking)
        check("face without pose = looking", classifyGaze(faceDetected: true, pose: nil, thresholds: t) == .looking)
        // Partial pose: a single known axis must still catch a turn, and a missing
        // axis must not cause a false not-looking (even with a calibration offset).
        check("yaw-only: big yaw -> notLooking", classifyGaze(faceDetected: true, yaw: 40, pitch: nil, thresholds: t) == .notLooking)
        check("yaw-only: small yaw -> looking", classifyGaze(faceDetected: true, yaw: 5, pitch: nil, thresholds: t) == .looking)
        check("pitch-only: big pitch -> notLooking", classifyGaze(faceDetected: true, yaw: nil, pitch: 30, thresholds: t) == .notLooking)
        check("no axis known but face -> looking", classifyGaze(faceDetected: true, yaw: nil, pitch: nil, thresholds: t) == .looking)
        check("missing axis ignores its offset",
              classifyGaze(faceDetected: true, yaw: 0, pitch: nil,
                           thresholds: GazeThresholds(yawDegrees: 20, pitchDegrees: 15, pitchOffsetDegrees: 25)) == .looking)
        check("offset recenters pitch",
              classifyGaze(faceDetected: true,
                           pose: HeadPose(yawDegrees: 0, pitchDegrees: 25),
                           thresholds: GazeThresholds(yawDegrees: 20, pitchDegrees: 15, pitchOffsetDegrees: 25)) == .looking)

        // smoother
        var sm = AttentionSmoother(confirmFrames: 3, initial: .looking)
        _ = sm.update(.notLooking); _ = sm.update(.notLooking)
        check("smoother holds before confirm", sm.current == .looking)
        _ = sm.update(.notLooking)
        check("smoother confirms after N frames", sm.current == .notLooking)
        _ = sm.update(.looking)
        check("smoother resets instantly on look-back", sm.current == .looking)
        // a single stray look-away should not flip a stable looking state
        var sm2 = AttentionSmoother(confirmFrames: 3, initial: .looking)
        _ = sm2.update(.notLooking); _ = sm2.update(.looking); _ = sm2.update(.notLooking)
        check("stray glance ignored", sm2.current == .looking)
        // A one-frame face-detection dropout (.away) must NOT end a not-looking stretch.
        var sm3 = AttentionSmoother(confirmFrames: 3, initial: .looking)
        _ = sm3.update(.notLooking); _ = sm3.update(.notLooking); _ = sm3.update(.notLooking)
        check("smoother reaches notLooking", sm3.current == .notLooking)
        _ = sm3.update(.away)
        check("single away frame keeps notLooking", sm3.current == .notLooking)
        _ = sm3.update(.away); _ = sm3.update(.away)
        check("sustained away confirms away", sm3.current == .away)
        var sm4 = AttentionSmoother(confirmFrames: 3, initial: .notLooking)
        _ = sm4.update(.looking)
        check("look-back to looking is instant", sm4.current == .looking)

        // timer
        var tm = NotLookingTimer(thresholdSeconds: 30)
        check("timer started event", tm.update(isNotLooking: true, monoNow: 0, wallNow: 1000).contains(.started(at: 1000)))
        check("no early alert", !hasAlert(tm.update(isNotLooking: true, monoNow: 10, wallNow: 1010)))
        check("alert at threshold", hasAlert(tm.update(isNotLooking: true, monoNow: 31, wallNow: 1031)))
        check("alert fires only once", !hasAlert(tm.update(isNotLooking: true, monoNow: 40, wallNow: 1040)))
        check("ended on look-back", hasEnded(tm.update(isNotLooking: false, monoNow: 45, wallNow: 1045)))
        check("elapsed zero after end", tm.elapsed(now: 46) == 0)
        // a second episode can alert again
        _ = tm.update(isNotLooking: true, monoNow: 100, wallNow: 1100)
        check("second episode re-arms", hasAlert(tm.update(isNotLooking: true, monoNow: 131, wallNow: 1131)))

        // stats
        var st = DailyStats(dayKey: "2026-07-05")
        st.addTime(.looking, seconds: 10); st.addTime(.notLooking, seconds: 5); st.addTime(.away, seconds: 3)
        check("stats accumulate", st.lookingSeconds == 10 && st.notLookingSeconds == 5 && st.awaySeconds == 3)
        check("present seconds", st.presentSeconds == 15)
        check("focus fraction", abs(st.focusFraction - (10.0 / 15.0)) < 1e-9)

        // settings round-trip + tolerant decode
        var s = Settings(); s.thresholdSeconds = 42
        if let data = try? JSONEncoder().encode(s), let back = try? JSONDecoder().decode(Settings.self, from: data) {
            check("settings round-trip", back.thresholdSeconds == 42)
        } else { check("settings round-trip", false) }
        let partial = Data("{\"thresholdSeconds\": 99}".utf8)
        if let back = try? JSONDecoder().decode(Settings.self, from: partial) {
            check("tolerant partial decode", back.thresholdSeconds == 99 && back.thresholds.yawDegrees == 20)
            check("tolerant decode fills new fields", back.repeatAlert == true && back.soundName == "Alarm")
        } else { check("tolerant partial decode", false) }
        check("alert defaults", Settings.default.soundEnabled && Settings.default.repeatAlert && Settings.default.soundName == "Alarm" && Settings.default.repeatSeconds == 5)
        check("threshold/pitch/steadiness defaults", Settings.default.thresholdSeconds == 10 && Settings.default.thresholds.pitchDegrees == 10 && Settings.default.thresholds.yawDegrees == 20 && Settings.default.confirmationFrames == 10)
        check("synth produces wav", (AlertSynth.wav(for: "Alarm")?.count ?? 0) > 44 && AlertSynth.wav(for: "Submarine") == nil)
        var loud = Settings(); loud.repeatSeconds = 999; loud.sanitize()
        check("repeatSeconds clamped", loud.repeatSeconds == 60)

        // duration formatting
        check("format 8s", formatDuration(8) == "8s")
        check("format 90s", formatDuration(90) == "1m 30s")
        check("format 3700s", formatDuration(3700) == "1h 01m")

        // Vision pipeline runs end-to-end on a blank buffer (no camera needed).
        check("vision pipeline runs (0 faces on blank frame)", visionBlankRuns())

        print(ok ? "[selftest] ALL PASSED" : "[selftest] FAILURES PRESENT")
        return ok
    }

    private static func visionBlankRuns() -> Bool {
        var pb: CVPixelBuffer?
        let attrs = [
            kCVPixelBufferCGImageCompatibilityKey: true,
            kCVPixelBufferCGBitmapContextCompatibilityKey: true
        ] as CFDictionary
        let status = CVPixelBufferCreate(kCFAllocatorDefault, 640, 480, kCVPixelFormatType_32BGRA, attrs, &pb)
        guard status == kCVReturnSuccess, let buffer = pb else { return false }
        let reading = VisionProcessor().process(pixelBuffer: buffer)
        return reading.faceDetected == false
    }
}
