import Foundation
import Observation
import QuartzCore
import Synchronization

/// The one emulated console in this app.
@MainActor @Observable
final class Emulator {
    static let shared = Emulator()

    /// The game that is loaded, if any.
    private(set) var currentGameID: Game.ID?

    /// A short message shown over the screen for a moment.
    struct Notice: Equatable {
        let id = UUID()
        let text: String
    }
    private(set) var notice: Notice?

    /// How fast the game runs, as a multiple of the console's own speed.
    private(set) var speed = PlaySpeed.normal

    /// Shows the latest frame; screen views host this layer.
    @ObservationIgnored let screenLayer: CALayer = {
        let layer = CALayer()
        layer.backgroundColor = CGColor.black
        layer.contentsGravity = .resize  // the screen view sizes it to the chosen shape
        layer.magnificationFilter = .nearest
        return layer
    }()

    @ObservationIgnored private var started = false
    @ObservationIgnored private var audio: AudioOutput?
    @ObservationIgnored private let mailbox = FrameMailbox()
    /// Where the loaded game's battery-backed RAM is kept, and what was last written there.
    @ObservationIgnored private var saveRAMFile: SaveRAMFile?
    @ObservationIgnored private var saveRAMTimer: Timer?
    private var runner: CoreRunner { .shared }

    static let supportDirectory: URL = {
        let url = URL.applicationSupportDirectory.appendingPathComponent("Hachi", isDirectory: true)
        try? FileManager.default.createDirectory(at: url.appendingPathComponent("Saves", isDirectory: true),
                                                 withIntermediateDirectories: true)
        return url
    }()

    /// In-game saves, one "<ROM name>.srm" per game, as RetroArch names them.
    static var saveRAMDirectory: URL {
        supportDirectory.appendingPathComponent("Saves", isDirectory: true)
    }

    /// Loads the game's ROM (and its in-game save) and starts it.
    func play(_ game: Game, completion: (@MainActor (Bool) -> Void)? = nil) {
        startIfNeeded()
        writeSaveRAM()
        let rom: Data
        do {
            rom = try Data(contentsOf: game.rom)
        } catch {
            showNotice(String(localized: "Could not read the ROM file"))
            completion?(false)
            return
        }
        let file = SaveRAMFile(url: Self.saveRAMDirectory
            .appendingPathComponent(game.rom.deletingPathExtension().lastPathComponent)
            .appendingPathExtension("srm"))
        let saveRAM = try? Data(contentsOf: file.url)
        file.lastWritten = saveRAM
        saveRAMFile = file
        currentGameID = game.id
        let path = game.rom.path
        runner.perform { [runner] in
            let ok = runner.load(rom: rom, path: path, saveRAM: saveRAM)
            Task { @MainActor in
                if !ok {
                    Emulator.shared.showNotice(String(localized: "This ROM could not be loaded"))
                }
                completion?(ok)
            }
        }
    }

    func reset() {
        runner.perform { [runner] in runner.reset() }
    }

    func setButtons(_ mask: UInt16, port: Int) {
        runner.setButtons(mask, port: port)
    }

    func setSpeed(_ newSpeed: Double) {
        guard newSpeed != speed else { return }
        speed = newSpeed
        runner.setSpeed(newSpeed)
        showNotice(String(localized: "Speed \(PlaySpeed.title(newSpeed))"))
    }

    /// Steps the speed faster (positive `count`) or slower (negative).
    func changeSpeed(by count: Int) {
        guard currentGameID != nil else { return }
        setSpeed(PlaySpeed.step(from: speed, by: count))
    }

    func showNotice(_ text: String) {
        notice = Notice(text: text)
    }

    /// The frame on screen now.
    var currentFrame: CGImage? {
        guard let contents = screenLayer.contents, CFGetTypeID(contents as CFTypeRef) == CGImage.typeID else {
            return nil
        }
        return (contents as! CGImage)
    }

    /// Saves the machine state to `url`; calls `completion` with the result.
    func saveState(to url: URL, completion: @escaping @MainActor (Bool) -> Void) {
        runner.perform { [runner] in
            let ok: Bool
            if let data = runner.serialize() {
                ok = (try? data.write(to: url)) != nil
            } else {
                ok = false
            }
            Task { @MainActor in completion(ok) }
        }
    }

    /// Restores a state of `game`, loading the game first if it isn't running.
    func loadState(from url: URL, game: Game, completion: @escaping @MainActor (Bool) -> Void) {
        let restore = { [runner] in
            runner.perform {
                let ok = (try? Data(contentsOf: url)).map(runner.unserialize) ?? false
                Task { @MainActor in completion(ok) }
            }
        }
        if currentGameID == game.id {
            restore()
        } else {
            play(game) { ok in
                if ok { restore() } else { completion(false) }
            }
        }
    }

    /// Writes the in-game save to disk if it changed. With `wait`, blocks
    /// until done (for quitting).
    func writeSaveRAM(wait: Bool = false) {
        guard let file = saveRAMFile else { return }
        let job: @Sendable () -> Void = { [runner] in
            file.write(runner.saveRAM())
        }
        if wait {
            runner.performAndWait(job)
        } else {
            runner.perform(job)
        }
    }

    private func startIfNeeded() {
        guard !started else { return }
        started = true

        let mailbox = mailbox
        runner.onFrame = { image in
            // Only one frame waits for the main thread at a time; newer ones replace it.
            if mailbox.put(image) {
                DispatchQueue.main.async {
                    MainActor.assumeIsolated { Emulator.shared.presentFrame() }
                }
            }
        }
        runner.start(directory: Self.supportDirectory)

        let audio = AudioOutput(ring: runner.audio)
        audio.start()
        self.audio = audio

        // Battery-backed saves happen whenever the game writes them, so check
        // for changes now and then rather than only when quitting.
        saveRAMTimer = Timer.scheduledTimer(withTimeInterval: 10, repeats: true) { _ in
            MainActor.assumeIsolated { Emulator.shared.writeSaveRAM() }
        }
    }

    private func presentFrame() {
        guard let image = mailbox.take() else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        screenLayer.contents = image
        CATransaction.commit()
    }
}

/// A game's battery-backed RAM file. Written from the core thread.
final class SaveRAMFile: @unchecked Sendable {
    let url: URL
    private let lock = NSLock()
    private var _lastWritten: Data?

    init(url: URL) {
        self.url = url
    }

    var lastWritten: Data? {
        get { lock.withLock { _lastWritten } }
        set { lock.withLock { _lastWritten = newValue } }
    }

    /// Writes `data` unless it is what the file already holds.
    func write(_ data: Data?) {
        guard let data, data != lastWritten else { return }
        do {
            try data.write(to: url, options: .atomic)
            lastWritten = data
        } catch {
            NSLog("Hachi: could not write \(url.lastPathComponent): \(error)")
        }
    }
}

/// Holds at most one frame on its way to the main thread.
final class FrameMailbox: Sendable {
    private let slot = Mutex<CGImage?>(nil)

    /// Stores the frame; returns true if the slot was empty (so the main
    /// thread needs to be told).
    func put(_ image: CGImage) -> Bool {
        slot.withLock { slot in
            defer { slot = image }
            return slot == nil
        }
    }

    func take() -> CGImage? {
        slot.withLock { slot in
            defer { slot = nil }
            return slot
        }
    }
}
