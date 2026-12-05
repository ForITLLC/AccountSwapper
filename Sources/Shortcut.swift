import AppKit
import Carbon.HIToolbox
import SwiftUI

struct Shortcut: Codable, Equatable {
    let keyCode: UInt32
    let modifiers: UInt32
    let keyName: String

    static let standard = Shortcut(keyCode: UInt32(kVK_ANSI_S), modifiers: UInt32(controlKey | optionKey | cmdKey), keyName: "S")

    private static let modifierKeys: [(NSEvent.ModifierFlags, UInt32, String, String)] = [
        (.control, UInt32(controlKey), "⌃", "Control"),
        (.option, UInt32(optionKey), "⌥", "Option"),
        (.shift, UInt32(shiftKey), "⇧", "Shift"),
        (.command, UInt32(cmdKey), "⌘", "Command"),
    ]

    private static let functionKeys: [Int: String] = Dictionary(uniqueKeysWithValues: [
        kVK_F1, kVK_F2, kVK_F3, kVK_F4, kVK_F5, kVK_F6, kVK_F7, kVK_F8, kVK_F9, kVK_F10,
        kVK_F11, kVK_F12, kVK_F13, kVK_F14, kVK_F15, kVK_F16, kVK_F17, kVK_F18, kVK_F19, kVK_F20,
    ].enumerated().map { ($0.element, "F\($0.offset + 1)") })

    var display: String {
        Self.modifierKeys.filter { modifiers & $0.1 != 0 }.map { $0.2 }.joined() + keyName
    }

    var spoken: String {
        (Self.modifierKeys.filter { modifiers & $0.1 != 0 }.map { $0.3 } + [keyName]).joined(separator: " plus ")
    }

    init(keyCode: UInt32, modifiers: UInt32, keyName: String) {
        self.keyCode = keyCode
        self.modifiers = modifiers
        self.keyName = keyName
    }

    init?(event: NSEvent) {
        let code = Int(event.keyCode)
        let modifiers = Self.modifierKeys.reduce(UInt32(0)) { mask, modifier in
            event.modifierFlags.contains(modifier.0) ? mask | modifier.1 : mask
        }
        if let functionKey = Self.functionKeys[code] {
            self.init(keyCode: UInt32(code), modifiers: modifiers, keyName: functionKey)
            return
        }
        guard modifiers & UInt32(controlKey | optionKey | cmdKey) != 0,
              let characters = event.charactersIgnoringModifiers,
              characters.count == 1,
              let scalar = characters.unicodeScalars.first,
              CharacterSet.alphanumerics.union(.punctuationCharacters).union(.symbols).contains(scalar)
        else { return nil }
        self.init(keyCode: UInt32(code), modifiers: modifiers, keyName: characters.uppercased())
    }
}

final class GlobalShortcut {
    private var handler: EventHandlerRef?
    private var reference: EventHotKeyRef?
    private var nextID: UInt32 = 1
    private let action: @MainActor () -> Void

    init(action: @escaping @MainActor () -> Void) {
        self.action = action
    }

    func register(_ shortcut: Shortcut) -> Bool {
        if handler == nil {
            var event = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
            let result = InstallEventHandler(GetApplicationEventTarget(), { _, _, context in
                guard let context else { return OSStatus(eventNotHandledErr) }
                let shortcut = Unmanaged<GlobalShortcut>.fromOpaque(context).takeUnretainedValue()
                DispatchQueue.main.async { shortcut.action() }
                return noErr
            }, 1, &event, Unmanaged.passUnretained(self).toOpaque(), &handler)
            guard result == noErr else { return false }
        }
        let identifier = EventHotKeyID(signature: 0x41535750, id: nextID)
        var registration: EventHotKeyRef?
        let result = RegisterEventHotKey(shortcut.keyCode, shortcut.modifiers, identifier,
                                         GetApplicationEventTarget(), 0, &registration)
        guard result == noErr, let registration else { return false }
        clear()
        reference = registration
        nextID &+= 1
        return true
    }

    func clear() {
        if let reference { UnregisterEventHotKey(reference) }
        reference = nil
    }

    deinit {
        clear()
        if let handler { RemoveEventHandler(handler) }
    }
}

struct ShortcutRecorder: NSViewRepresentable {
    var shortcut: Shortcut?
    var onRecord: (Shortcut) -> Void

    func makeNSView(context: Context) -> RecorderButton {
        RecorderButton()
    }

    func updateNSView(_ button: RecorderButton, context: Context) {
        button.shortcut = shortcut
        button.onRecord = onRecord
    }
}

final class RecorderButton: NSButton {
    var onRecord: ((Shortcut) -> Void)?
    var shortcut: Shortcut? { didSet { if !recording { updateTitle() } } }

    private var recording = false

    init() {
        super.init(frame: .zero)
        bezelStyle = .rounded
        target = self
        action = #selector(beginRecording)
        setAccessibilityLabel("Record global shortcut")
        updateTitle()
    }

    required init?(coder: NSCoder) { fatalError("This control is created in code.") }

    override var acceptsFirstResponder: Bool { true }

    @objc private func beginRecording() {
        guard window?.makeFirstResponder(self) == true else { return }
        recording = true
        title = "Press a shortcut…"
        setAccessibilityValue("Recording. Press Escape to cancel.")
    }

    override func keyDown(with event: NSEvent) {
        guard recording else { return super.keyDown(with: event) }
        if Int(event.keyCode) == kVK_Escape {
            finishRecording()
        } else if let choice = Shortcut(event: event) {
            finishRecording()
            onRecord?(choice)
        } else {
            title = "Try ⌃, ⌥, ⌘, or F1–F20"
            setAccessibilityValue("Use a modifier or a function key.")
        }
    }

    override func resignFirstResponder() -> Bool {
        finishRecording()
        return super.resignFirstResponder()
    }

    private func finishRecording() {
        recording = false
        updateTitle()
    }

    private func updateTitle() {
        title = shortcut?.display ?? "Record Shortcut…"
        setAccessibilityValue(shortcut?.spoken ?? "No shortcut")
    }
}
