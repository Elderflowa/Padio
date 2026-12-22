import GameController

/// Turns controller buttons into PadActions. Directions repeat while held.
final class GamepadInput {
    static let shared = GamepadInput()
    private var timers: [ObjectIdentifier: Timer] = [:]
    private var started = false

    func start() {
        guard !started else { return }
        started = true
        let center = NotificationCenter.default
        center.addObserver(forName: .GCControllerDidConnect, object: nil, queue: .main) { [weak self] note in
            if let controller = note.object as? GCController {
                self?.attach(controller)
                AppState.shared.showToast("\(controller.vendorName ?? "Controller") connected")
            }
        }
        GCController.controllers().forEach(attach)
    }

    private func attach(_ controller: GCController) {
        guard let pad = controller.extendedGamepad else { return }
        bind(pad.dpad.up, .up, repeating: true)
        bind(pad.dpad.down, .down, repeating: true)
        bind(pad.dpad.left, .left, repeating: true)
        bind(pad.dpad.right, .right, repeating: true)
        bind(pad.leftThumbstick.up, .up, repeating: true)
        bind(pad.leftThumbstick.down, .down, repeating: true)
        bind(pad.leftThumbstick.left, .left, repeating: true)
        bind(pad.leftThumbstick.right, .right, repeating: true)
        bind(pad.buttonA, .a, repeating: false)
        bind(pad.buttonB, .b, repeating: false)
        bind(pad.buttonX, .x, repeating: false)
        bind(pad.buttonY, .y, repeating: false)
        bind(pad.leftShoulder, .lb, repeating: false)
        bind(pad.rightShoulder, .rb, repeating: false)
        bind(pad.leftTrigger, .lt, repeating: false)
        bind(pad.rightTrigger, .rt, repeating: false)
        bind(pad.buttonMenu, .menu, repeating: false)
    }

    private func bind(_ button: GCControllerButtonInput, _ action: PadAction, repeating: Bool) {
        let id = ObjectIdentifier(button)
        button.pressedChangedHandler = { [weak self] _, _, pressed in
            guard let self else { return }
            self.timers[id]?.invalidate()
            self.timers[id] = nil
            guard pressed else { return }
            self.send(action)
            if repeating {
                self.timers[id] = Timer.scheduledTimer(withTimeInterval: 0.4, repeats: false) { [weak self] _ in
                    guard let self else { return }
                    self.timers[id] = Timer.scheduledTimer(withTimeInterval: 0.11, repeats: true) { [weak self] _ in
                        self?.send(action)
                    }
                }
            }
        }
    }

    private func send(_ action: PadAction) {
        DispatchQueue.main.async { AppState.shared.input.send(action) }
    }
}
