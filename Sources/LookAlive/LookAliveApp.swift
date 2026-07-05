import SwiftUI
import AppKit

/// Shared, lazily-created singletons so the AppDelegate and the SwiftUI scene
/// observe the same engine/store instances.
enum AppEnvironment {
    static let store = SettingsStore()
    static let engine = MonitorEngine(store: store)
    static var verbose = false
}

/// Entry point. Routes `--self-test` / `--console` before starting the GUI.
@main
struct EntryPoint {
    static func main() {
        let args = CommandLine.arguments
        if args.contains("--self-test") {
            exit(SelfTest.run() ? 0 : 1)
        }
        #if DEBUG
        if args.contains("--render-ui") {
            RenderUI.run()
            exit(0)
        }
        if args.contains("--gen-sounds") {
            for name in AlertSynth.names {
                if let data = AlertSynth.wav(for: name) {
                    let path = "/tmp/lookalive_\(name).wav"
                    try? data.write(to: URL(fileURLWithPath: path))
                    print(path)
                }
            }
            exit(0)
        }
        if args.contains("--gen-iconset") {
            let idx = args.firstIndex(of: "--gen-iconset")
            let dir = (idx.map { $0 + 1 < args.count ? args[$0 + 1] : nil } ?? nil) ?? "/tmp/LookAlive.iconset"
            IconGen.writeIconset(to: dir)
            exit(0)
        }
        #endif
        AppEnvironment.verbose = args.contains("--console") || args.contains("-v")
        LookAliveApp.main()
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        // Belt-and-suspenders with LSUIElement: never show a Dock icon / main window.
        NSApp.setActivationPolicy(.accessory)
        AppEnvironment.engine.verbose = AppEnvironment.verbose
        AppEnvironment.engine.start()
    }

    func applicationWillTerminate(_ notification: Notification) {
        // Flush any stats accumulated since the last throttled write.
        AppEnvironment.engine.flush()
    }
}

struct LookAliveApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var engine = AppEnvironment.engine
    @StateObject private var store = AppEnvironment.store

    var body: some Scene {
        MenuBarExtra {
            PopoverView(engine: engine, store: store)
        } label: {
            MenuBarLabel(engine: engine)
        }
        .menuBarExtraStyle(.window)
    }
}
