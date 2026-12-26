import Foundation
import Testing
@testable import Hachi

@Suite struct FaceLayoutTests {
    @Test func nintendoControllersPlayTheButtonWithTheirLetter() {
        for category in ["Switch Pro Controller", "Nintendo Switch Joy-Con (L/R)", "Joy-Con (L/R)"] {
            let layout = FaceLayout(productCategory: category)
            #expect(layout == .nintendo)
            #expect([layout.buttonA, layout.buttonB] == [.a, .b])
        }
    }

    @Test func otherControllersPlayTheButtonInTheirPlace() {
        for category in ["Xbox One", "DualSense", "MFi"] {
            let layout = FaceLayout(productCategory: category)
            #expect(layout == .positional)
            // A at the bottom is the NES's B, B on the right its A.
            #expect([layout.buttonA, layout.buttonB] == [.b, .a])
        }
    }
}

@Suite struct PlaySpeedTests {
    @Test func stepsAndStopsAtTheEnds() {
        #expect(PlaySpeed.step(from: 1, by: 1) == 1.25)
        #expect(PlaySpeed.step(from: 1, by: -1) == 0.75)
        #expect(PlaySpeed.step(from: 4, by: 1) == 4)
        #expect(PlaySpeed.step(from: 0.25, by: -1) == 0.25)
    }

    @Test func titles() {
        #expect(PlaySpeed.title(2) == "2×")
        #expect(PlaySpeed.title(0.25) == "0.25×")
    }
}

@Suite struct AudioResamplerTests {
    private func run(_ resampler: inout AudioResampler, frames: Int, speed: Double) -> [Int16] {
        // Frame i holds (i, -i).
        let input = (0..<frames).flatMap { [Int16($0), Int16(-$0)] }
        var output: [Int16] = []
        input.withUnsafeBufferPointer { resampler.resample($0.baseAddress!, frames: frames, speed: speed, into: &output) }
        return output
    }

    @Test func fasterPlayGivesFewerFrames() {
        var resampler = AudioResampler()
        #expect(run(&resampler, frames: 8, speed: 2) == [0, 0, 2, -2, 4, -4, 6, -6])
    }

    @Test func slowerPlayGivesMoreFrames() {
        var resampler = AudioResampler()
        #expect(run(&resampler, frames: 2, speed: 0.5) == [0, 0, 0, 0, 1, -1, 1, -1])
    }

    @Test func keepsItsPlaceAcrossBatches() {
        var resampler = AudioResampler()
        let total = (0..<10).map { _ in run(&resampler, frames: 5, speed: 1.5).count / 2 }.reduce(0, +)
        #expect(total == 34)  // ceil(50 / 1.5)
    }
}

@Suite struct ScreenAspectTests {
    @Test func ratiosMatchNES() {
        #expect(abs(Double(ScreenAspect.television.ratio) - 4.0 / 3.0) < 1e-6)
        #expect(abs(Double(ScreenAspect.pixel.ratio) - 16.0 / 15.0) < 1e-6)
    }
}

@Suite struct ROMExtensionTests {
    @Test func recognizesSupportedNESExtensions() {
        for ext in ["nes", "fds", "unf", "unif"] {
            #expect(romExtensions.contains(ext))
        }
        #expect(!romExtensions.contains("sfc"))
    }
}
