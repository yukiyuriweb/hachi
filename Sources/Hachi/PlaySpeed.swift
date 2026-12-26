import Foundation

/// The speeds a game can run at, as multiples of the console's own.
enum PlaySpeed {
    static let steps: [Double] = [0.25, 0.5, 0.75, 1, 1.25, 1.5, 2, 3, 4]
    static let normal = 1.0

    /// The speed `count` steps faster (or, if negative, slower) than
    /// `speed`, stopping at the slowest and fastest.
    static func step(from speed: Double, by count: Int) -> Double {
        let index = steps.firstIndex { $0 >= speed } ?? steps.count - 1
        return steps[min(max(index + count, 0), steps.count - 1)]
    }

    /// "2×", "0.5×".
    static func title(_ speed: Double) -> String {
        speed.formatted(.number.precision(.fractionLength(0...2))) + "×"
    }
}

/// Changes the length of the core's audio to match the play speed, so that
/// the speakers get audio at the rate they play it: faster play gives fewer
/// samples (and a higher pitch), slower play more (and a lower one).
struct AudioResampler {
    /// Where the next output sample is taken, in input frames from the start
    /// of the next batch.
    private var position = 0.0

    /// Resamples interleaved stereo `input` (`frames` frames) for `speed`,
    /// replacing the contents of `output`.
    mutating func resample(_ input: UnsafePointer<Int16>, frames: Int, speed: Double, into output: inout [Int16]) {
        output.removeAll(keepingCapacity: true)
        while position < Double(frames) {
            let frame = Int(position)
            output.append(input[frame * 2])
            output.append(input[frame * 2 + 1])
            position += speed
        }
        position -= Double(frames)
    }

    mutating func reset() {
        position = 0
    }
}
