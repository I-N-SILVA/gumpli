import AppKit
import Carbon.HIToolbox
import Observation

@Observable
@MainActor
final class HotKeyCenter {
    static let shared = HotKeyCenter()

    var onTrigger: (() -> Void)?

    private var hotKeyRef: EventHotKeyRef?
    private var registeredCode: UInt32?
    private var registeredModifiers: UInt32?
    private var registrationGeneration = 0
    private var registrationID: UInt32 = 0
    private(set) var registrationError: String?
    private var handlerRef: EventHandlerRef?
    private let signature: OSType = 0x50535459

    private init() {}

    func start() {
        installHandlerIfNeeded()
        reload()
    }

    private func installHandlerIfNeeded() {
        guard handlerRef == nil else { return }
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard),
                                 eventKind: OSType(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, _, _ -> OSStatus in
            DispatchQueue.main.async { HotKeyCenter.shared.onTrigger?() }
            return noErr
        }, 1, &spec, nil, &handlerRef)
    }

    /// Re-registers the global hotkey.
    ///
    /// The old registration has to be released before the new one can take the same
    /// combination, so a failed `RegisterEventHotKey` leaves the app with no hotkey at
    /// all. That is unrecoverable without a relaunch, and it is one of the ways the bar
    /// "stops opening" (issue #64). Another process can hold the combination briefly
    /// during login or a display change, so retry a few times before giving up, and put
    /// the old registration back if the new one will not take.
    func reload() {
        registrationGeneration += 1
        let generation = registrationGeneration
        let keyCode = UInt32(Settings.shared.hotkeyKeyCode)
        let modifiers = UInt32(Settings.shared.hotkeyModifiers)
        if hotKeyRef != nil, registeredCode == keyCode, registeredModifiers == modifiers { return }
        tryRegister(keyCode:keyCode,modifiers:modifiers,generation:generation,attempts:5)
    }

    func recoverAfterWake() {
        if let reference=hotKeyRef { UnregisterEventHotKey(reference) }
        hotKeyRef=nil;registeredCode=nil;registeredModifiers=nil
        reload()
    }

    private func tryRegister(keyCode:UInt32,modifiers:UInt32,generation:Int,attempts:Int) {
        guard generation == registrationGeneration else { return }
        registrationID &+= 1
        let id=EventHotKeyID(signature:signature,id:registrationID)
        var candidate:EventHotKeyRef?
        let result=RegisterEventHotKey(keyCode,modifiers,id,GetApplicationEventTarget(),0,&candidate)
        if result == noErr, let candidate {
            // A failed new binding must never release the working old one.
            if let previous=hotKeyRef { UnregisterEventHotKey(previous) }
            hotKeyRef=candidate;registeredCode=keyCode;registeredModifiers=modifiers
            registrationError=nil
            return
        }
        registrationError="This shortcut is unavailable. Choose another, or use the menu bar to open Gumpli."
        guard attempts > 0 else { return }
        DispatchQueue.main.asyncAfter(deadline:.now()+1) { [weak self] in
            self?.tryRegister(keyCode:keyCode,modifiers:modifiers,generation:generation,attempts:attempts-1)
        }
    }

    static func describe(keyCode: Int, modifiers: Int) -> String {
        var s = ""
        if modifiers & controlKey != 0 { s += "⌃" }
        if modifiers & optionKey  != 0 { s += "⌥" }
        if modifiers & shiftKey   != 0 { s += "⇧" }
        if modifiers & cmdKey     != 0 { s += "⌘" }
        s += keyName(for: keyCode)
        return s
    }

    static func keyName(for keyCode: Int) -> String {
        let map: [Int: String] = [
            kVK_ANSI_A: "A", kVK_ANSI_B: "B", kVK_ANSI_C: "C", kVK_ANSI_D: "D",
            kVK_ANSI_E: "E", kVK_ANSI_F: "F", kVK_ANSI_G: "G", kVK_ANSI_H: "H",
            kVK_ANSI_I: "I", kVK_ANSI_J: "J", kVK_ANSI_K: "K", kVK_ANSI_L: "L",
            kVK_ANSI_M: "M", kVK_ANSI_N: "N", kVK_ANSI_O: "O", kVK_ANSI_P: "P",
            kVK_ANSI_Q: "Q", kVK_ANSI_R: "R", kVK_ANSI_S: "S", kVK_ANSI_T: "T",
            kVK_ANSI_U: "U", kVK_ANSI_V: "V", kVK_ANSI_W: "W", kVK_ANSI_X: "X",
            kVK_ANSI_Y: "Y", kVK_ANSI_Z: "Z",
            kVK_ANSI_0: "0", kVK_ANSI_1: "1", kVK_ANSI_2: "2", kVK_ANSI_3: "3",
            kVK_ANSI_4: "4", kVK_ANSI_5: "5", kVK_ANSI_6: "6", kVK_ANSI_7: "7",
            kVK_ANSI_8: "8", kVK_ANSI_9: "9",
            kVK_Space: String(localized: "Space"), kVK_Return: "↩", kVK_Escape: "⎋",
            kVK_ANSI_Period: ".", kVK_ANSI_Comma: ",", kVK_ANSI_Slash: "/"
        ]
        return map[keyCode] ?? "?"
    }
}
