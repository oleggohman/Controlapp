import AppKit
import AVFoundation
import CoreAudio
import Foundation
import UserNotifications

/// System-wide side effects used by system actions (speech, audio, notifications, desktop, Wi-Fi).
/// Errors are `ActionError`.
public protocol SystemControlActuator: Sendable {
    /// Speaks `text` with the default voice; returns when speech has finished.
    func speak(_ text: String) async throws
    /// Whether the default output device is muted.
    func isOutputMuted() async throws -> Bool
    /// Mutes or unmutes the default output device.
    func setOutputMuted(_ muted: Bool) async throws
    /// Posts a user notification, asking for permission on first use.
    func postNotification(title: String, body: String) async throws
    /// Asks for notification permission up front; never throws (a refusal surfaces on the next post).
    func requestNotificationAuthorization() async
    /// Sets the desktop picture of every screen to the image file at `url`.
    func setDesktopImage(_ url: URL) async throws
    /// Turns the Wi-Fi radio on or off.
    func setWiFiPower(_ on: Bool) async throws
}

public extension SystemControlActuator {
    /// Default: nothing to ask for.
    func requestNotificationAuthorization() async {}
}

/// `SystemControlActuator` backed by AVSpeechSynthesizer, the CoreAudio HAL, UNUserNotificationCenter,
/// NSWorkspace and CoreWLAN. Thin adapter, not unit-tested.
public struct MacSystemControlActuator: SystemControlActuator {
    public init() {}

    // MARK: Speech

    public func speak(_ text: String) async throws {
        let timeout = Self.speechTimeout(for: text)
        guard await SpeechSession.speak(text, timeout: timeout) else {
            throw ActionError.failed("Speech did not finish within \(Int(timeout)) s and was stopped")
        }
    }

    /// Longest time speaking `text` may take before it is stopped: 0.2 s per character (several times
    /// the normal speaking rate), at least 10 s.
    static func speechTimeout(for text: String) -> TimeInterval {
        max(10, Double(text.count) * 0.2)
    }

    // MARK: Mute

    public func isOutputMuted() async throws -> Bool {
        var address = Self.muteAddress
        let device = try Self.defaultOutputDevice()
        guard AudioObjectHasProperty(device, &address) else {
            throw ActionError.failed("Output device has no mute control")
        }
        var value: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        guard AudioObjectGetPropertyData(device, &address, 0, nil, &size, &value) == noErr else {
            throw ActionError.failed("Could not read mute state")
        }
        return value != 0
    }

    public func setOutputMuted(_ muted: Bool) async throws {
        var address = Self.muteAddress
        let device = try Self.defaultOutputDevice()
        var settable: DarwinBoolean = false
        guard AudioObjectHasProperty(device, &address),
              AudioObjectIsPropertySettable(device, &address, &settable) == noErr, settable.boolValue
        else {
            throw ActionError.failed("Output device has no mute control")
        }
        var value: UInt32 = muted ? 1 : 0
        let status = AudioObjectSetPropertyData(device, &address, 0, nil, UInt32(MemoryLayout<UInt32>.size), &value)
        guard status == noErr else { throw ActionError.failed("Could not set mute state (\(status))") }
    }

    private static var muteAddress: AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyMute,
            mScope: kAudioDevicePropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain
        )
    }

    private static func defaultOutputDevice() throws -> AudioObjectID {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var device = AudioObjectID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil,
                                         &size, &device) == noErr,
              device != kAudioObjectUnknown
        else {
            throw ActionError.failed("No default output device")
        }
        return device
    }

    // MARK: Notifications

    public func postNotification(title: String, body: String) async throws {
        // UNUserNotificationCenter traps outside an app bundle (e.g. `swift run`).
        guard Bundle.main.bundleIdentifier != nil else {
            throw ActionError.failed("Notifications require the app bundle")
        }
        let center = UNUserNotificationCenter.current()
        do {
            guard try await center.requestAuthorization(options: [.alert, .sound]) else {
                throw ActionError.failed("Notifications are not allowed")
            }
            let content = UNMutableNotificationContent()
            content.title = title
            content.body = body
            try await center.add(UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil))
        } catch let error as ActionError {
            throw error
        } catch {
            throw ActionError.failed(error.localizedDescription)
        }
    }

    public func requestNotificationAuthorization() async {
        guard Bundle.main.bundleIdentifier != nil else { return }
        _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])
    }

    // MARK: Desktop

    public func setDesktopImage(_ url: URL) async throws {
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory), !isDirectory.boolValue else {
            throw ActionError.failed("No image file at \(url.path)")
        }
        let failure: String? = await MainActor.run {
            for screen in NSScreen.screens {
                do {
                    try NSWorkspace.shared.setDesktopImageURL(url, for: screen, options: [:])
                } catch {
                    return error.localizedDescription
                }
            }
            return nil
        }
        if let failure { throw ActionError.failed(failure) }
    }

    // MARK: Wi-Fi

    public func setWiFiPower(_ on: Bool) async throws {
        try CoreWLANWiFiProbe().setPower(on)
    }
}

/// Keeps an `AVSpeechSynthesizer` alive until its utterance finishes or the timeout expires, then resumes
/// the caller.
@MainActor
private final class SpeechSession: NSObject, AVSpeechSynthesizerDelegate {
    private let synthesizer = AVSpeechSynthesizer()
    private var continuation: CheckedContinuation<Void, Never>?
    /// Sessions in flight; a session removes itself when done.
    private static var active: Set<SpeechSession> = []

    /// Returns false when the synthesizer reported neither the end nor a cancellation within `timeout`
    /// seconds, so speech was stopped; the caller is never left waiting for a delegate call.
    static func speak(_ text: String, timeout: TimeInterval) async -> Bool {
        let session = SpeechSession()
        active.insert(session)
        var timedOut = false
        let watchdog = Task { @MainActor in
            try? await Task.sleep(for: .seconds(timeout))
            // Nothing to do when the utterance already ended (the continuation is gone).
            guard !Task.isCancelled, session.continuation != nil else { return }
            timedOut = true
            session.synthesizer.stopSpeaking(at: .immediate)
            session.finish()
        }
        await withCheckedContinuation { continuation in
            session.continuation = continuation
            session.synthesizer.delegate = session
            session.synthesizer.speak(AVSpeechUtterance(string: text))
        }
        watchdog.cancel()
        active.remove(session)
        return !timedOut
    }

    private func finish() {
        continuation?.resume()
        continuation = nil
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        Task { @MainActor in self.finish() }
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        Task { @MainActor in self.finish() }
    }
}
