import CoreAudio
import Foundation

/// Identifies one listener added through `MicrophoneHAL.addListener`.
struct AudioListenerToken: Hashable, Sendable {
    let rawValue: UInt
}

/// The CoreAudio HAL operations `MicrophoneActivityObserver` needs. Injectable so tests can replace the HAL.
@MainActor
protocol MicrophoneHAL: AnyObject {
    /// Every CoreAudio process object; `nil` when the HAL query fails.
    func processObjects() -> [AudioObjectID]?
    func isRunningInput(_ process: AudioObjectID) -> Bool
    /// Calls `handler` on the main actor whenever `selector` of `object` changes; `nil` when the HAL refuses.
    func addListener(object: AudioObjectID, selector: AudioObjectPropertySelector,
                     handler: @escaping @MainActor () -> Void) -> AudioListenerToken?
    /// Removes the listener; its handler is not called again, not even for a change already on its way.
    func removeListener(_ token: AudioListenerToken)
}

/// `MicrophoneHAL` backed by CoreAudio. Thin adapter; the tests cover its listener bookkeeping with the two HAL
/// calls replaced, not the real HAL.
///
/// Uses the function-pointer listener API. The block API (`AudioObjectAddPropertyListenerBlock`) cannot be
/// used from Swift: the HAL matches a listener by block identity, and Swift wraps a closure in a new block
/// object on every call, so `AudioObjectRemovePropertyListenerBlock` removes nothing and still returns `noErr`.
/// Here a listener is identified by the proc (one function for all listeners) plus its client data, which is
/// the token itself and not a pointer, so a callback arriving after removal has nothing to dangle on.
@MainActor
final class CoreAudioMicrophoneHAL: MicrophoneHAL {
    private struct Entry {
        var object: AudioObjectID
        var selector: AudioObjectPropertySelector
        var handler: @MainActor () -> Void
    }

    /// Shared by all instances: the listener proc has no context but the token. Starts at 1 because the
    /// token travels as a pointer bit pattern.
    private static var nextToken: UInt = 1
    private static var entries: [UInt: Entry] = [:]

    /// Runs on a HAL thread; only hops to the main queue, where the token is looked up.
    private static let listenerProc: AudioObjectPropertyListenerProc = { _, _, _, clientData in
        let token = UInt(bitPattern: clientData)
        DispatchQueue.main.async {
            MainActor.assumeIsolated { CoreAudioMicrophoneHAL.entries[token]?.handler() }
        }
        return noErr
    }

    /// Signature shared by `AudioObjectAddPropertyListener` and `AudioObjectRemovePropertyListener`.
    typealias ListenerCall = (AudioObjectID, UnsafePointer<AudioObjectPropertyAddress>,
                              AudioObjectPropertyListenerProc, UnsafeMutableRawPointer?) -> OSStatus

    private let addCall: ListenerCall
    private let removeCall: ListenerCall

    /// The two HAL calls are parameters so tests can check what the HAL is asked to add and remove.
    init(add: @escaping ListenerCall = AudioObjectAddPropertyListener,
         remove: @escaping ListenerCall = AudioObjectRemovePropertyListener) {
        addCall = add
        removeCall = remove
    }

    func processObjects() -> [AudioObjectID]? {
        CoreAudioProcessProbe.processObjects()
    }

    func isRunningInput(_ process: AudioObjectID) -> Bool {
        CoreAudioProcessProbe.isRunningInput(process)
    }

    func addListener(object: AudioObjectID, selector: AudioObjectPropertySelector,
                     handler: @escaping @MainActor () -> Void) -> AudioListenerToken? {
        let token = Self.nextToken
        var address = CoreAudioProcessProbe.address(selector)
        guard addCall(object, &address, Self.listenerProc, UnsafeMutableRawPointer(bitPattern: token)) == noErr
        else { return nil }
        Self.nextToken += 1
        Self.entries[token] = Entry(object: object, selector: selector, handler: handler)
        return AudioListenerToken(rawValue: token)
    }

    func removeListener(_ token: AudioListenerToken) {
        remove(token)
    }

    /// Removes the listener and returns the HAL status; `nil` when the token is not installed.
    /// The status is an error for objects that are already gone; nothing is left to remove then.
    @discardableResult
    func remove(_ token: AudioListenerToken) -> OSStatus? {
        guard let entry = Self.entries.removeValue(forKey: token.rawValue) else { return nil }
        var address = CoreAudioProcessProbe.address(entry.selector)
        return removeCall(entry.object, &address, Self.listenerProc,
                          UnsafeMutableRawPointer(bitPattern: token.rawValue))
    }
}
