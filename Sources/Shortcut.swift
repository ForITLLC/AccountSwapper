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
        let safeModifiers = modifiers & UInt32(controlKey | optionKey) != 0
            || modifiers & UInt32(cmdKey | shiftKey) == UInt32(cmdKey | shiftKey)
        guard safeModifiers else { return nil }
        if code == kVK_Space {
            self.init(keyCode: UInt32(code), modifiers: modifiers, keyName: "Space")
            return
        }
        guard let characters = event.charactersIgnoringModifiers,
              characters.count == 1,
              let scalar = characters.unicodeScalars.first,
              CharacterSet.alphanumerics.union(.punctuationCharacters).union(.symbols).contains(scalar)
        else { return nil }
        self.init(keyCode: UInt32(code), modifiers: modifiers, keyName: characters.uppercased())
    }
}

final class GlobalShortcut {
    private static let signature: OSType = 0x41535750
    private var handler: EventHandlerRef?
    private var reference: EventHotKeyRef?
    private var nextID: UInt32 = 1
    private var registeredID: UInt32?
    private let action: @MainActor () -> Void

    init(action: @escaping @MainActor () -> Void) {
        self.action = action
    }

    func register(_ shortcut: Shortcut) -> Bool {
        if handler == nil {
            var event = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
            let result = InstallEventHandler(GetApplicationEventTarget(), { _, event, context in
                guard let event, let context else { return OSStatus(eventNotHandledErr) }
                let shortcut = Unmanaged<GlobalShortcut>.fromOpaque(context).takeUnretainedValue()
                var identifier = EventHotKeyID()
                let result = GetEventParameter(event, EventParamName(kEventParamDirectObject),
                                               EventParamType(typeEventHotKeyID), nil,
                                               MemoryLayout<EventHotKeyID>.size, nil, &identifier)
                guard result == noErr, identifier.signature == GlobalShortcut.signature,
                      identifier.id == shortcut.registeredID else { return OSStatus(eventNotHandledErr) }
                let eventID = identifier.id
                DispatchQueue.main.async {
                    if eventID == shortcut.registeredID { shortcut.action() }
                }
                return noErr
            }, 1, &event, Unmanaged.passUnretained(self).toOpaque(), &handler)
            guard result == noErr else { return false }
        }
        let identifier = EventHotKeyID(signature: Self.signature, id: nextID)
        var registration: EventHotKeyRef?
        let result = RegisterEventHotKey(shortcut.keyCode, shortcut.modifiers, identifier,
                                         GetApplicationEventTarget(), 0, &registration)
        guard result == noErr, let registration else { return false }
        clear()
        reference = registration
        registeredID = identifier.id
        nextID &+= 1
        return true
    }

    func clear() {
        if let reference { UnregisterEventHotKey(reference) }
        reference = nil
        registeredID = nil
    }

    deinit {
        clear()
        if let handler { RemoveEventHandler(handler) }
    }
}

struct ShortcutRecorder: NSViewRepresentable {
    var shortcut: Shortcut?
    var onStart: () -> Void
    var onFinish: (Shortcut?) -> Void

    func makeNSView(context: Context) -> RecorderButton {
        RecorderButton()
    }

    func updateNSView(_ button: RecorderButton, context: Context) {
        button.shortcut = shortcut
        button.onStart = onStart
        button.onFinish = onFinish
    }
}

final class RecorderButton: NSButton {
    var onStart: (() -> Void)?
    var onFinish: ((Shortcut?) -> Void)?
    var shortcut: Shortcut? { didSet { if keyMonitor == nil { updateTitle() } } }

    private var keyMonitor: Any?
    private var focusObserver: NSObjectProtocol?

    init() {
        super.init(frame: .zero)
        bezelStyle = .rounded
        target = self
        action = #selector(beginRecording)
        updateTitle()
    }

    required init?(coder: NSCoder) { fatalError("This control is created in code.") }

    override var acceptsFirstResponder: Bool { true }

    @objc private func beginRecording() {
        guard keyMonitor == nil, let window, window.makeFirstResponder(self) else { return }
        onStart?()
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .leftMouseDown, .rightMouseDown]) { [weak self] event in
            guard let self else { return event }
            if event.type != .keyDown {
                let clickedRecorder = event.window === self.window
                    && self.bounds.contains(self.convert(event.locationInWindow, from: nil))
                self.finishRecording(nil)
                return clickedRecorder ? nil : event
            }
            guard event.window === self.window else { return event }
            let shortcutModifiers: NSEvent.ModifierFlags = [.control, .option, .command]
            if Int(event.keyCode) == kVK_Tab, event.modifierFlags.intersection(shortcutModifiers).isEmpty {
                self.finishRecording(nil)
                return event
            }
            self.record(event)
            return nil
        }
        guard keyMonitor != nil else {
            onFinish?(nil)
            return
        }
        focusObserver = NotificationCenter.default.addObserver(forName: NSWindow.didResignKeyNotification,
                                                               object: window, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.finishRecording(nil) }
        }
        title = "Recording… (Esc)"
        setAccessibilityLabel("Recording a shortcut. Press Escape to cancel.")
        announce("Recording shortcut. Press Escape to cancel.")
    }

    private func record(_ event: NSEvent) {
        if event.isARepeat { return }
        if Int(event.keyCode) == kVK_Escape {
            finishRecording(nil)
        } else if let choice = Shortcut(event: event) {
            finishRecording(choice)
        } else {
            announce("Use Control, Option, Command plus Shift, or a function key. Press Escape to cancel.")
        }
    }

    override func resignFirstResponder() -> Bool {
        finishRecording(nil)
        return super.resignFirstResponder()
    }

    override func viewWillMove(toWindow newWindow: NSWindow?) {
        if newWindow == nil { finishRecording(nil) }
        super.viewWillMove(toWindow: newWindow)
    }

    private func finishRecording(_ choice: Shortcut?) {
        guard let keyMonitor else { return }
        NSEvent.removeMonitor(keyMonitor)
        self.keyMonitor = nil
        if let focusObserver { NotificationCenter.default.removeObserver(focusObserver) }
        focusObserver = nil
        updateTitle()
        onFinish?(choice)
    }

    private func updateTitle() {
        title = shortcut?.display ?? "Record Shortcut…"
        setAccessibilityLabel("Record global shortcut. \(shortcut?.spoken ?? "No shortcut")")
    }

    private func announce(_ message: String) {
        NSAccessibility.post(element: self, notification: .announcementRequested, userInfo: [
            .announcement: message,
            .priority: NSAccessibilityPriorityLevel.high.rawValue,
        ])
    }
}
