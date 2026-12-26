import AppKit
import Carbon.HIToolbox
import SwiftUI

/// The game screen. Takes keyboard focus and plays controller 1 from the
/// keyboard; ⌘ shortcuts still reach the app's menus.
struct ScreenView: NSViewRepresentable {
    let emulator: Emulator
    let aspect: ScreenAspect

    func makeNSView(context: Context) -> ScreenNSView {
        ScreenNSView(emulator: emulator)
    }

    func updateNSView(_ view: ScreenNSView, context: Context) {
        view.aspect = aspect
    }
}

final class ScreenNSView: NSView {
    private let emulator: Emulator
    /// Keys currently held that map to controller buttons.
    private var heldKeys: Set<Int> = []

    var aspect: ScreenAspect = .television {
        didSet { if aspect != oldValue { needsLayout = true } }
    }

    init(emulator: Emulator) {
        self.emulator = emulator
        super.init(frame: .zero)
        wantsLayer = true
        layer?.backgroundColor = CGColor.black
        layer?.addSublayer(emulator.screenLayer)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    /// The largest rectangle of the chosen shape that fits, centred.
    private var screenRect: CGRect {
        let ratio = aspect.ratio
        var size = bounds.size
        if size.width / max(size.height, 1) > ratio {
            size.width = size.height * ratio
        } else {
            size.height = size.width / ratio
        }
        return CGRect(x: bounds.midX - size.width / 2, y: bounds.midY - size.height / 2,
                      width: size.width, height: size.height)
    }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        emulator.screenLayer.frame = screenRect
        CATransaction.commit()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        window?.makeFirstResponder(self)
        NotificationCenter.default.removeObserver(self)
        if let window {
            NotificationCenter.default.addObserver(
                self, selector: #selector(windowDidResignKey), name: NSWindow.didResignKeyNotification, object: window)
        }
    }

    override func resignFirstResponder() -> Bool {
        releaseAllKeys()
        return super.resignFirstResponder()
    }

    @objc private func windowDidResignKey(_ notification: Notification) {
        releaseAllKeys()
    }

    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
    }

    override func keyDown(with event: NSEvent) {
        if event.modifierFlags.contains(.command) {
            super.keyDown(with: event)
            return
        }
        setKey(Int(event.keyCode), down: true)
    }

    override func keyUp(with event: NSEvent) {
        setKey(Int(event.keyCode), down: false)
    }

    override func flagsChanged(with event: NSEvent) {
        if Int(event.keyCode) == kVK_RightShift {
            setKey(kVK_RightShift, down: event.modifierFlags.contains(.shift))
        }
    }

    private func setKey(_ keyCode: Int, down: Bool) {
        guard KeyboardPad.map[keyCode] != nil else { return }
        if down {
            heldKeys.insert(keyCode)
        } else {
            heldKeys.remove(keyCode)
        }
        updateButtons()
    }

    private func releaseAllKeys() {
        heldKeys.removeAll()
        updateButtons()
    }

    private func updateButtons() {
        PadInput.shared.keyboard = heldKeys.reduce(0) { mask, key in
            mask | (KeyboardPad.map[key]?.bit ?? 0)
        }
    }
}
