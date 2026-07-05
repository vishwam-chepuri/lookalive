import SwiftUI
import AppKit
import AVFoundation
import LookAliveCore

/// The menu-bar icon: an SF Symbol reflecting the current state.
struct MenuBarLabel: View {
    @ObservedObject var engine: MonitorEngine

    var body: some View {
        Image(systemName: symbol)
            .accessibilityLabel(Text(StateDisplay.text(for: engine)))
    }

    private var symbol: String {
        if engine.cameraAuthorization == .denied || engine.cameraAuthorization == .restricted || engine.cameraUnavailable {
            return "exclamationmark.triangle"
        }
        switch engine.state {
        case .looking: return "eye"
        case .notLooking: return "eye.slash"
        case .away: return "figure.walk"
        case .paused: return "pause.circle"
        }
    }
}

/// Shared helpers for rendering the current state.
enum StateDisplay {
    static func text(for engine: MonitorEngine) -> String {
        if engine.cameraAuthorization == .denied || engine.cameraAuthorization == .restricted {
            return "Camera access denied"
        }
        if engine.cameraUnavailable { return "Camera unavailable" }
        switch engine.state {
        case .looking: return "Looking at screen"
        case .notLooking: return "Looking away"
        case .away: return "Away from desk"
        case .paused: return "Paused"
        }
    }

    static func shortText(for engine: MonitorEngine) -> String {
        switch engine.state {
        case .looking: return "Looking"
        case .notLooking: return "Looking away"
        case .away: return "Away"
        case .paused: return "Paused"
        }
    }

    static func color(for engine: MonitorEngine) -> Color {
        if engine.cameraAuthorization == .denied || engine.cameraAuthorization == .restricted { return .red }
        if engine.cameraUnavailable { return .red }
        switch engine.state {
        case .looking: return .green
        case .notLooking: return .orange
        case .away: return .gray
        case .paused: return .gray
        }
    }
}

// MARK: - Popover

struct PopoverView: View {
    @ObservedObject var engine: MonitorEngine
    @ObservedObject var store: SettingsStore
    @State private var launchEnabled: Bool
    @State private var showSettings: Bool

    init(engine: MonitorEngine, store: SettingsStore, startExpanded: Bool = false) {
        _engine = ObservedObject(wrappedValue: engine)
        _store = ObservedObject(wrappedValue: store)
        _showSettings = State(initialValue: startExpanded)
        _launchEnabled = State(initialValue: LaunchAtLogin.isEnabled)
    }

    // Synthesized alarm-style presets first, then a few macOS system sounds.
    private static let alertSounds = ["Alarm", "Siren", "Two-Tone", "Chime", "Pulse",
                                      "Submarine", "Glass", "Hero", "Sosumi", "Funk"]

    private var cameraDenied: Bool {
        engine.cameraAuthorization == .denied || engine.cameraAuthorization == .restricted
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            header
            stateCard
            statTiles
            actionRow
            if showSettings {
                Divider().padding(.top, 2)
                settingsPanel
            }
        }
        .padding(12)
        .frame(width: 300)
        .onAppear {
            engine.setPreviewActive(true)
            launchEnabled = LaunchAtLogin.isEnabled
        }
        .onDisappear { engine.setPreviewActive(false) }
    }

    // MARK: header

    private var header: some View {
        HStack(spacing: 7) {
            Image(systemName: "eye.fill").font(.system(size: 13)).foregroundStyle(.secondary)
            Text("LookAlive").font(.system(size: 13, weight: .semibold))
            Spacer()
            Button {
                withAnimation(.easeInOut(duration: 0.15)) { showSettings.toggle() }
            } label: {
                Image(systemName: "slider.horizontal.3")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(showSettings ? Color.accentColor : .secondary)
            }
            .buttonStyle(.plain)
            .help("Settings")
        }
    }

    // MARK: state card (preview / paused / denied / unavailable)

    @ViewBuilder
    private var stateCard: some View {
        if cameraDenied {
            infoCard(icon: "exclamationmark.triangle.fill", tint: .red,
                     title: "Camera access denied",
                     message: "Allow camera access for LookAlive, then relaunch.",
                     action: ("Open System Settings", openCameraSettings))
        } else if engine.cameraUnavailable && !engine.isPaused {
            infoCard(icon: "video.slash.fill", tint: .red,
                     title: "Camera unavailable",
                     message: "Make sure a camera is connected and not in use, then retry.",
                     action: ("Retry", { engine.retryCamera() }))
        } else if engine.isPaused {
            infoCard(icon: "pause.circle.fill", tint: .secondary,
                     title: "Monitoring paused", message: "The camera is off.", action: nil)
        } else {
            CameraPreviewView(engine: engine)
        }
    }

    private func infoCard(icon: String, tint: Color, title: String, message: String,
                          action: (String, () -> Void)?) -> some View {
        VStack(spacing: 8) {
            Image(systemName: icon).font(.system(size: 24)).foregroundStyle(tint)
            Text(title).font(.system(size: 12, weight: .semibold))
            Text(message).font(.system(size: 11)).foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            if let action {
                Button(action.0, action: action.1).buttonStyle(.bordered).controlSize(.small)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 18)
        .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 12))
    }

    // MARK: stats

    private var statTiles: some View {
        HStack(spacing: 6) {
            StatTile(value: "\(Int((engine.today.focusFraction * 100).rounded()))%", label: "Focus", accent: .green)
            StatTile(value: shortDuration(engine.today.lookingSeconds), label: "Focused")
            StatTile(value: shortDuration(engine.today.notLookingSeconds), label: "Distracted")
            StatTile(value: "\(engine.today.alertCount)", label: "Alerts")
        }
    }

    // MARK: primary actions

    private var actionRow: some View {
        HStack(spacing: 8) {
            Button { engine.togglePause() } label: {
                Label(engine.isPaused ? "Resume" : "Pause",
                      systemImage: engine.isPaused ? "play.fill" : "pause.fill")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .tint(engine.isPaused ? .green : .accentColor)

            Button { engine.calibrateCenter() } label: {
                Label("Calibrate", systemImage: "scope").frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
            .disabled(engine.currentPose == nil || engine.isPaused)
            .help("Set your current head position as looking-straight center")
        }
        .controlSize(.regular)
    }

    // MARK: settings (collapsible)

    private var settingsPanel: some View {
        VStack(alignment: .leading, spacing: 11) {
            sliderRow("Alert after", value: $store.settings.thresholdSeconds,
                      range: 5...300, step: 5, display: "\(Int(store.settings.thresholdSeconds))s")
            sliderRow("Yaw sensitivity", value: $store.settings.thresholds.yawDegrees,
                      range: 5...60, step: 1, display: "±\(Int(store.settings.thresholds.yawDegrees))°")
            sliderRow("Pitch sensitivity", value: $store.settings.thresholds.pitchDegrees,
                      range: 5...60, step: 1, display: "±\(Int(store.settings.thresholds.pitchDegrees))°")

            HStack {
                Text("Steadiness").font(.system(size: 12))
                Spacer()
                Text("\(store.settings.confirmationFrames)f")
                    .font(.system(size: 12, weight: .semibold)).monospacedDigit()
                    .foregroundStyle(.secondary)
                Stepper("", value: $store.settings.confirmationFrames, in: 1...20)
                    .labelsHidden().controlSize(.small)
            }

            Toggle(isOn: $store.settings.soundEnabled) {
                Text("Play sound on alert").font(.system(size: 12))
            }
            .toggleStyle(.switch).controlSize(.small)

            if store.settings.soundEnabled {
                HStack(spacing: 6) {
                    Text("Sound").font(.system(size: 12))
                    Spacer()
                    Picker("", selection: $store.settings.soundName) {
                        ForEach(Self.alertSounds, id: \.self) { Text($0).tag($0) }
                    }
                    .labelsHidden().controlSize(.small).frame(width: 118)
                    Button { engine.previewAlertSound() } label: {
                        Image(systemName: "play.circle").font(.system(size: 14))
                    }
                    .buttonStyle(.borderless).help("Preview sound")
                }
                Toggle(isOn: $store.settings.repeatAlert) {
                    Text("Repeat until you look back").font(.system(size: 12))
                }
                .toggleStyle(.switch).controlSize(.small)

                if store.settings.repeatAlert {
                    HStack {
                        Text("Repeat every").font(.system(size: 12))
                        Spacer()
                        Text("\(Int(store.settings.repeatSeconds))s")
                            .font(.system(size: 12, weight: .semibold)).monospacedDigit()
                            .foregroundStyle(.secondary)
                        Stepper("", value: $store.settings.repeatSeconds, in: 1...30, step: 1)
                            .labelsHidden().controlSize(.small)
                    }
                }
            }

            Toggle(isOn: launchBinding) {
                Text("Launch at login").font(.system(size: 12))
            }
            .toggleStyle(.switch).controlSize(.small)

            HStack {
                Spacer()
                Button("Quit LookAlive", role: .destructive) {
                    NSApplication.shared.terminate(nil)
                }
                .buttonStyle(.borderless).font(.system(size: 12))
            }
            .padding(.top, 2)
        }
    }

    private func sliderRow(_ title: String, value: Binding<Double>,
                           range: ClosedRange<Double>, step: Double, display: String) -> some View {
        VStack(spacing: 3) {
            HStack {
                Text(title).font(.system(size: 12))
                Spacer()
                Text(display).font(.system(size: 12, weight: .semibold)).monospacedDigit()
                    .foregroundStyle(.secondary)
            }
            Slider(value: value, in: range, step: step).controlSize(.small)
        }
    }

    // MARK: helpers

    private var launchBinding: Binding<Bool> {
        Binding(
            get: { launchEnabled },
            set: { newValue in
                _ = LaunchAtLogin.setEnabled(newValue)
                launchEnabled = LaunchAtLogin.isEnabled
                if launchEnabled != newValue { LaunchAtLogin.openLoginItemsSettings() }
            }
        )
    }

    private func openCameraSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Camera") {
            NSWorkspace.shared.open(url)
        }
    }

    private func shortDuration(_ seconds: TimeInterval) -> String {
        let t = Int(seconds.rounded())
        if t >= 3600 { return "\(t / 3600)h\((t % 3600) / 60)m" }
        if t >= 60 { return "\(t / 60)m" }
        return "\(t)s"
    }
}

// MARK: - Stat tile

private struct StatTile: View {
    let value: String
    let label: String
    var accent: Color = .primary

    var body: some View {
        VStack(spacing: 2) {
            Text(value)
                .font(.system(size: 15, weight: .semibold, design: .rounded))
                .foregroundStyle(accent)
                .lineLimit(1).minimumScaleFactor(0.7)
            Text(label)
                .font(.system(size: 9, weight: .medium))
                .textCase(.uppercase)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 8)
        .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 8))
    }
}
