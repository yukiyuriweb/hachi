import Carbon.HIToolbox
import CFCEUmm
import GameController
import SwiftUI

/// The NES controller's buttons, as libretro numbers them.
enum PadButton: UInt32, CaseIterable {
    case b = 0
    case select = 2
    case start = 3
    case up = 4
    case down = 5
    case left = 6
    case right = 7
    case a = 8

    var bit: UInt16 { 1 << UInt16(rawValue) }

    var title: String {
        switch self {
        case .b: "B"
        case .select: "SELECT"
        case .start: "START"
        case .up: "↑"
        case .down: "↓"
        case .left: "←"
        case .right: "→"
        case .a: "A"
        }
    }
}

/// The Mac keyboard as controller 1.
enum KeyboardPad {
    static let map: [Int: PadButton] = [
        kVK_UpArrow: .up, kVK_DownArrow: .down, kVK_LeftArrow: .left, kVK_RightArrow: .right,
        kVK_ANSI_X: .a, kVK_ANSI_Z: .b,
        kVK_Return: .start, kVK_RightShift: .select, kVK_Space: .select,
    ]

    /// Key names for the Settings window, in button order.
    static let legend: [(PadButton, String)] = [
        (.up, "↑ ↓ ← →"), (.a, "X"), (.b, "Z"),
        (.start, "Return"), (.select, String(localized: "Space or right Shift")),
    ]
}

/// Which of the NES buttons a controller's A and B elements play.
///
/// The GameController framework names most controllers' face buttons by
/// position, Xbox style (A at the bottom), but Nintendo's by the letters
/// printed on them (A on the right). The NES has Nintendo's layout (B on the
/// left/bottom, A on the right), so on a Nintendo controller each button plays
/// the one with its own letter, and on any other the one in its place.
enum FaceLayout: Equatable {
    case positional
    case nintendo

    init(productCategory: String) {
        let category = productCategory.lowercased()
        self = category.contains("switch") || category.contains("joy-con") || category.contains("nintendo")
            ? .nintendo : .positional
    }

    var buttonA: PadButton { self == .nintendo ? .a : .b }
    var buttonB: PadButton { self == .nintendo ? .b : .a }
}

/// Combines the keyboard and game controllers into the two controller ports.
/// Controllers connected to the Mac take ports 1 and 2 in the order they were
/// connected; the keyboard also plays controller 1.
@MainActor
final class PadInput {
    static let shared = PadInput()

    /// Buttons held on the keyboard.
    var keyboard: UInt16 = 0 {
        didSet { push() }
    }
    /// Buttons held on each port by game controllers.
    private var masks: [UInt16] = [0, 0]
    private var controllers: [GCController] = []
    /// Whether each controller's left and right triggers (ZL, ZR) were held,
    /// so that holding one changes the speed only once.
    private var triggersHeld: [ObjectIdentifier: (left: Bool, right: Bool)] = [:]

    private func push() {
        Emulator.shared.setButtons(keyboard | masks[0], port: 0)
        Emulator.shared.setButtons(masks[1], port: 1)
    }

    func start() {
        GCController.shouldMonitorBackgroundEvents = false
        NotificationCenter.default.addObserver(forName: .GCControllerDidConnect, object: nil, queue: .main) { note in
            // Delivered on the main queue (see `queue: .main`).
            nonisolated(unsafe) let controller = note.object as? GCController
            MainActor.assumeIsolated {
                if let controller { PadInput.shared.connect(controller) }
            }
        }
        NotificationCenter.default.addObserver(forName: .GCControllerDidDisconnect, object: nil, queue: .main) { note in
            // Delivered on the main queue (see `queue: .main`).
            nonisolated(unsafe) let controller = note.object as? GCController
            MainActor.assumeIsolated {
                if let controller { PadInput.shared.disconnect(controller) }
            }
        }
        GCController.controllers().forEach(connect)
    }

    private func connect(_ controller: GCController) {
        guard !controllers.contains(controller), let pad = controller.extendedGamepad else { return }
        controllers.append(controller)
        pad.valueChangedHandler = { pad, _ in
            MainActor.assumeIsolated { PadInput.shared.update(controller, pad) }
        }
    }

    private func disconnect(_ controller: GCController) {
        controllers.removeAll { $0 == controller }
        triggersHeld[ObjectIdentifier(controller)] = nil
        masks = [0, 0]
        for controller in controllers {
            if let pad = controller.extendedGamepad { update(controller, pad) }
        }
        push()
    }

    private func update(_ controller: GCController, _ pad: GCExtendedGamepad) {
        guard let port = controllers.firstIndex(of: controller), port < masks.count else { return }
        let layout = FaceLayout(productCategory: controller.productCategory)
        let leftTrigger = pad.leftTrigger.isPressed, rightTrigger = pad.rightTrigger.isPressed
        var mask: UInt16 = 0
        let pressed: [(Bool, PadButton)] = [
            (pad.buttonA.isPressed, layout.buttonA), (pad.buttonB.isPressed, layout.buttonB),
            (pad.buttonMenu.isPressed, .start), (pad.buttonOptions?.isPressed ?? false, .select),
            (pad.dpad.up.isPressed || pad.leftThumbstick.yAxis.value > 0.5, .up),
            (pad.dpad.down.isPressed || pad.leftThumbstick.yAxis.value < -0.5, .down),
            (pad.dpad.left.isPressed || pad.leftThumbstick.xAxis.value < -0.5, .left),
            (pad.dpad.right.isPressed || pad.leftThumbstick.xAxis.value > 0.5, .right),
        ]
        for (isPressed, button) in pressed where isPressed {
            mask |= button.bit
        }
        masks[port] = mask
        push()

        let id = ObjectIdentifier(controller)
        let before = triggersHeld[id] ?? (false, false)
        triggersHeld[id] = (leftTrigger, rightTrigger)
        if leftTrigger && !before.left { Emulator.shared.changeSpeed(by: -1) }
        if rightTrigger && !before.right { Emulator.shared.changeSpeed(by: 1) }
    }
}
