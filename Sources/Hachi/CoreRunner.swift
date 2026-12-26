import CFCEUmm
import CoreGraphics
import Foundation
import Synchronization

/// Runs the FCEUmm core on its own thread at the console's frame rate.
///
/// The core is not thread-safe, so everything that touches it (loading a
/// game, saving state, resets) is queued with `perform` and runs on the core
/// thread between frames. Frames and audio leave through `onFrame` and
/// `audio`; controller state comes in through `setButtons`.
final class CoreRunner: @unchecked Sendable {
    static let shared = CoreRunner()

    /// FCEUmm defaults to 48 kHz on desktop platforms.
    static let sampleRate = 48_000.0

    let audio = AudioRing(capacityFrames: Int(sampleRate / 2))

    /// Called on the core thread with each finished frame.
    nonisolated(unsafe) var onFrame: (@Sendable (CGImage) -> Void)?

    private let jobs = Mutex<[@Sendable () -> Void]>([])
    /// Buttons held on each controller port, as RETRO_DEVICE_ID_JOYPAD bits.
    private let buttons = Mutex<[UInt16]>([0, 0])
    /// How fast the game runs, as a multiple of the console's own speed.
    private let requestedSpeed = Mutex<Double>(PlaySpeed.normal)

    // Core-thread state.
    private var started = false
    private var gameLoaded = false
    private var framesPerSecond = 60.0
    private var pixelFormat = RETRO_PIXEL_FORMAT_XRGB8888
    private var polledButtons: [UInt16] = [0, 0]
    private var speed = PlaySpeed.normal
    private var resampler = AudioResampler()
    private var resampled: [Int16] = []
    private var directory: UnsafeMutablePointer<CChar>?

    /// Initialises the core and starts the frame loop. Call once.
    func start(directory: URL) {
        precondition(!started)
        started = true
        self.directory = strdup(directory.path)

        retro_set_environment(coreEnvironment)
        retro_set_video_refresh(coreVideoRefresh)
        retro_set_audio_sample { _, _ in }
        retro_set_audio_sample_batch(coreAudioBatch)
        retro_set_input_poll(coreInputPoll)
        retro_set_input_state(coreInputState)
        retro_init()

        let thread = Thread { [self] in runLoop() }
        thread.name = "FCEUmm"
        thread.qualityOfService = .userInteractive
        thread.start()
    }

    /// Runs `job` on the core thread before the next frame.
    func perform(_ job: @escaping @Sendable () -> Void) {
        jobs.withLock { $0.append(job) }
    }

    /// Runs `job` on the core thread and waits for it (for app shutdown).
    func performAndWait(_ job: @escaping @Sendable () -> Void) {
        let done = DispatchSemaphore(value: 0)
        perform {
            job()
            done.signal()
        }
        done.wait()
    }

    func setButtons(_ mask: UInt16, port: Int) {
        buttons.withLock { $0[port] = mask }
    }

    func setSpeed(_ speed: Double) {
        requestedSpeed.withLock { $0 = speed }
    }

    // MARK: Core thread (call from `perform` jobs)

    /// Loads a ROM image, replacing any running game. Returns false if the
    /// core rejects it.
    func load(rom: Data, path: String, saveRAM: Data?) -> Bool {
        if gameLoaded {
            retro_unload_game()
            gameLoaded = false
        }
        let ok = rom.withUnsafeBytes { bytes in
            path.withCString { cPath in
                var info = retro_game_info(path: cPath, data: bytes.baseAddress, size: bytes.count, meta: nil)
                return retro_load_game(&info)
            }
        }
        guard ok else { return false }
        gameLoaded = true
        // The core reads no input until told what is plugged in.
        retro_set_controller_port_device(0, UInt32(RETRO_DEVICE_JOYPAD))
        retro_set_controller_port_device(1, UInt32(RETRO_DEVICE_JOYPAD))

        if let saveRAM, let memory = retro_get_memory_data(UInt32(RETRO_MEMORY_SAVE_RAM)) {
            let size = min(saveRAM.count, retro_get_memory_size(UInt32(RETRO_MEMORY_SAVE_RAM)))
            saveRAM.copyBytes(to: memory.assumingMemoryBound(to: UInt8.self), count: size)
        }
        var av = retro_system_av_info()
        retro_get_system_av_info(&av)
        if av.timing.fps > 0 {
            framesPerSecond = av.timing.fps
        }
        return true
    }

    /// The cartridge's battery-backed RAM (in-game saves), if it has any.
    func saveRAM() -> Data? {
        guard gameLoaded, let memory = retro_get_memory_data(UInt32(RETRO_MEMORY_SAVE_RAM)) else { return nil }
        let size = retro_get_memory_size(UInt32(RETRO_MEMORY_SAVE_RAM))
        return size > 0 ? Data(bytes: memory, count: size) : nil
    }

    func serialize() -> Data? {
        guard gameLoaded else { return nil }
        let size = retro_serialize_size()
        guard size > 0 else { return nil }
        var data = Data(count: size)
        let ok = data.withUnsafeMutableBytes { retro_serialize($0.baseAddress, $0.count) }
        return ok ? data : nil
    }

    func unserialize(_ data: Data) -> Bool {
        guard gameLoaded else { return false }
        return data.withUnsafeBytes { retro_unserialize($0.baseAddress, $0.count) }
    }

    func reset() {
        if gameLoaded {
            retro_reset()
        }
    }

    private func runLoop() {
        var next = DispatchTime.now().uptimeNanoseconds
        while true {
            let pending = jobs.withLock { queue in
                let pending = queue
                queue.removeAll()
                return pending
            }
            for job in pending {
                job()
            }
            let newSpeed = requestedSpeed.withLock { $0 }
            if newSpeed != speed {
                speed = newSpeed
                resampler.reset()
            }
            let period = UInt64(1_000_000_000 / (framesPerSecond * speed))
            if gameLoaded {
                retro_run()
            }

            next += period
            let now = DispatchTime.now().uptimeNanoseconds
            if next > now {
                // Let the audio buffer drain a little if the core runs ahead of it.
                let extra: UInt64 = audio.bufferedFrames > Int(Self.sampleRate / 8) ? 2_000_000 : 0
                Thread.sleep(forTimeInterval: Double(next - now + extra) / 1_000_000_000)
            } else if now - next > period * 5 {
                next = now  // Fell far behind (e.g. the Mac slept); don't try to catch up.
            }
        }
    }

    fileprivate func environment(_ command: UInt32, _ data: UnsafeMutableRawPointer?) -> Bool {
        switch Int32(command) {
        case RETRO_ENVIRONMENT_GET_SYSTEM_DIRECTORY, RETRO_ENVIRONMENT_GET_SAVE_DIRECTORY:
            data?.assumingMemoryBound(to: UnsafePointer<CChar>?.self).pointee = UnsafePointer(directory)
            return true
        case RETRO_ENVIRONMENT_SET_PIXEL_FORMAT:
            guard let data else { return false }
            let format = data.assumingMemoryBound(to: retro_pixel_format.self).pointee
            guard format == RETRO_PIXEL_FORMAT_RGB565 || format == RETRO_PIXEL_FORMAT_XRGB8888 else { return false }
            pixelFormat = format
            return true
        case RETRO_ENVIRONMENT_GET_AUDIO_VIDEO_ENABLE:
            data?.assumingMemoryBound(to: Int32.self).pointee = 3  // video and audio
            return true
        case RETRO_ENVIRONMENT_SET_GEOMETRY:
            return true  // The screen view scales whatever size arrives.
        default:
            // Core options stay at FCEUmm's defaults.
            return false
        }
    }

    fileprivate func videoRefresh(_ data: UnsafeRawPointer?, _ width: Int, _ height: Int, _ pitch: Int) {
        guard let data, width > 0, height > 0, let onFrame else { return }
        var pixels = [UInt32](repeating: 0, count: width * height)
        pixels.withUnsafeMutableBufferPointer { out in
            if pixelFormat == RETRO_PIXEL_FORMAT_RGB565 {
                for y in 0..<height {
                    let row = (data + y * pitch).assumingMemoryBound(to: UInt16.self)
                    for x in 0..<width {
                        let v = UInt32(row[x])
                        let r = (v >> 11) & 0x1f, g = (v >> 5) & 0x3f, b = v & 0x1f
                        let r8 = r << 3 | r >> 2, g8 = g << 2 | g >> 4, b8 = b << 3 | b >> 2
                        out[y * width + x] = 0xff00_0000 | r8 << 16 | g8 << 8 | b8
                    }
                }
            } else {
                for y in 0..<height {
                    let row = (data + y * pitch).assumingMemoryBound(to: UInt32.self)
                    for x in 0..<width {
                        out[y * width + x] = 0xff00_0000 | row[x]
                    }
                }
            }
        }
        let provider = CGDataProvider(data: Data(bytes: pixels, count: pixels.count * 4) as CFData)!
        let image = CGImage(
            width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4,
            space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue),
            provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
        if let image {
            onFrame(image)
        }
    }

    fileprivate func audioBatch(_ data: UnsafePointer<Int16>, frames: Int) {
        if speed == PlaySpeed.normal {
            audio.write(data, frames: frames)
        } else {
            resampler.resample(data, frames: frames, speed: speed, into: &resampled)
            resampled.withUnsafeBufferPointer { samples in
                if let base = samples.baseAddress {
                    audio.write(base, frames: samples.count / 2)
                }
            }
        }
    }

    fileprivate func pollInput() {
        polledButtons = buttons.withLock { $0 }
    }

    fileprivate func inputState(port: Int, device: UInt32, id: UInt32) -> Int16 {
        guard device == RETRO_DEVICE_JOYPAD, port < polledButtons.count else { return 0 }
        let mask = polledButtons[port]
        if id == RETRO_DEVICE_ID_JOYPAD_MASK {
            return Int16(bitPattern: mask)
        }
        guard id < 16 else { return 0 }
        return mask & (1 << id) != 0 ? 1 : 0
    }
}

// libretro takes plain C function pointers, so these forward to the runner.

private func coreEnvironment(_ command: UInt32, _ data: UnsafeMutableRawPointer?) -> Bool {
    CoreRunner.shared.environment(command, data)
}

private func coreVideoRefresh(_ data: UnsafeRawPointer?, _ width: UInt32, _ height: UInt32, _ pitch: Int) {
    CoreRunner.shared.videoRefresh(data, Int(width), Int(height), pitch)
}

private func coreAudioBatch(_ data: UnsafePointer<Int16>?, _ frames: Int) -> Int {
    if let data {
        CoreRunner.shared.audioBatch(data, frames: frames)
    }
    return frames
}

private func coreInputPoll() {
    CoreRunner.shared.pollInput()
}

private func coreInputState(_ port: UInt32, _ device: UInt32, _ index: UInt32, _ id: UInt32) -> Int16 {
    CoreRunner.shared.inputState(port: Int(port), device: device, id: id)
}
