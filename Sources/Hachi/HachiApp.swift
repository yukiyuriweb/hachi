import Observation
import SwiftUI

@main
struct HachiApp: App {
    @NSApplicationDelegateAdaptor private var appDelegate: AppDelegate
    @State private var library = Library(directory: Emulator.supportDirectory)

    private var currentGame: Game? {
        Emulator.shared.currentGameID.flatMap(library.game)
    }

    private var latestState: SaveState? {
        currentGame.flatMap { SaveStateStore.shared.states(for: $0.id).first }
    }

    private func restoreLatest() {
        guard let game = currentGame, let state = latestState else { return }
        SaveStateStore.shared.restore(state, of: game, in: .shared)
    }

    var body: some Scene {
        // A single window: the core runs one console per process.
        Window("Hachi", id: "main") {
            ContentView(library: library, emulator: .shared, saveStates: .shared, settings: .shared)
                .frame(minWidth: 640, minHeight: 420)
        }
        .defaultSize(width: 1040, height: 700)
        .commands {
            CommandGroup(replacing: .newItem) {}
            CommandGroup(replacing: .saveItem) {
                Button("Save State") { SaveStateStore.shared.save(.shared) }
                    .keyboardShortcut("s")
                    .disabled(Emulator.shared.currentGameID == nil)
                Button("Restore Latest State") { restoreLatest() }
                    .keyboardShortcut("s", modifiers: [.command, .shift])
                    .disabled(latestState == nil)
            }
            CommandMenu("Console") {
                Button("Reset") { Emulator.shared.reset() }
                    .keyboardShortcut("r")
                    .disabled(Emulator.shared.currentGameID == nil)
                Divider()
                Button("Faster") { Emulator.shared.changeSpeed(by: 1) }
                    .keyboardShortcut("]")
                    .disabled(Emulator.shared.currentGameID == nil || Emulator.shared.speed == PlaySpeed.steps.last)
                Button("Slower") { Emulator.shared.changeSpeed(by: -1) }
                    .keyboardShortcut("[")
                    .disabled(Emulator.shared.currentGameID == nil || Emulator.shared.speed == PlaySpeed.steps.first)
                Button("Normal Speed") { Emulator.shared.setSpeed(PlaySpeed.normal) }
                    .keyboardShortcut("0")
                    .disabled(Emulator.shared.speed == PlaySpeed.normal)
            }
        }

        Settings {
            SettingsView(settings: .shared)
        }
    }
}

/// ROM files opened from the Finder (double-click, Open With, or dropped on
/// the Dock icon), waiting for the window to add them to the library.
@MainActor @Observable
final class OpenedFiles {
    static let shared = OpenedFiles()
    var pending: [URL] = []

    /// Set by the window when it first appears, to bring it back once closed.
    @ObservationIgnored var openWindow: OpenWindowAction?

    func open(_ urls: [URL]) {
        pending.append(contentsOf: urls)
        // The window adds the games, so it must be there.
        showWindow()
    }

    /// Brings the main window in front: reopens it if it was closed,
    /// restores it from the Dock, or raises it above Settings.
    func showWindow() {
        NSApp.activate()
        guard let window = NSApp.windows.first(where: { $0.identifier?.rawValue == "main" }), window.isVisible || window.isMiniaturized else {
            openWindow?(id: "main")
            return
        }
        if window.isMiniaturized {
            window.deminiaturize(nil)
        }
        window.makeKeyAndOrderFront(nil)
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func application(_ application: NSApplication, open urls: [URL]) {
        MainActor.assumeIsolated { OpenedFiles.shared.open(urls) }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        MainActor.assumeIsolated { PadInput.shared.start() }
    }

    func applicationWillTerminate(_ notification: Notification) {
        // Don't lose in-game saves made since the last periodic write.
        MainActor.assumeIsolated { Emulator.shared.writeSaveRAM(wait: true) }
    }
}
