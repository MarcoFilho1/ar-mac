import Carbon.HIToolbox
import Foundation

/// Atalho global ⌥⌘A pela API de hotkeys do Carbon (não pede Acessibilidade).
/// Base: `GlobalHotKey.swift` do Falaí. Soltar a instância desregistra o atalho.
final class HotKey {
    private static let signature = OSType(0x41524D43) // "ARMC"

    private var ref: EventHotKeyRef?
    private var handler: EventHandlerRef?
    private let onPress: () -> Void

    /// Falha (nil) se outro app já registrou a mesma combinação.
    init?(keyCode: UInt32 = UInt32(kVK_ANSI_A), modifiers: UInt32 = UInt32(cmdKey | optionKey),
          onPress: @escaping () -> Void) {
        self.onPress = onPress
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let me = Unmanaged.passUnretained(self).toOpaque()
        let installed = InstallEventHandler(GetApplicationEventTarget(), { _, event, data in
            guard let data, let event else { return OSStatus(eventNotHandledErr) }
            var hit = EventHotKeyID()
            let status = GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                                           nil, MemoryLayout<EventHotKeyID>.size, nil, &hit)
            guard status == noErr, hit.signature == HotKey.signature else { return OSStatus(eventNotHandledErr) }
            // O Carbon chama o handler na main thread.
            Unmanaged<HotKey>.fromOpaque(data).takeUnretainedValue().onPress()
            return noErr
        }, 1, &spec, me, &handler)
        guard installed == noErr else { return nil }
        let id = EventHotKeyID(signature: Self.signature, id: 1)
        guard RegisterEventHotKey(keyCode, modifiers, id, GetApplicationEventTarget(), 0, &ref) == noErr else {
            if let handler { RemoveEventHandler(handler) }
            handler = nil
            return nil
        }
    }

    deinit {
        if let ref { UnregisterEventHotKey(ref) }
        if let handler { RemoveEventHandler(handler) }
    }
}
