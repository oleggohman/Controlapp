import AppKit
import CoreAudio
import CoreGraphics
import Foundation
import IOKit
import IOKit.ps

// MARK: - Power

/// Where the Mac currently draws power from.
public enum PowerSourceState: String, Hashable, Sendable {
    case ac
    case battery
}

/// Reads the providing power source.
public protocol PowerProbe: Sendable {
    /// `nil` when the power source cannot be determined.
    func powerSource() async -> PowerSourceState?
}

/// `PowerProbe` backed by IOKit power-source APIs (IOPS). A UPS counts as battery.
/// Thin adapter, not unit-tested.
public struct IOPSPowerProbe: PowerProbe {
    public init() {}

    public func powerSource() async -> PowerSourceState? {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let type = IOPSGetProvidingPowerSourceType(info)?.takeUnretainedValue() as String?
        else { return nil }
        switch type {
        case kIOPSACPowerValue: return .ac
        // "UPS Power" is kIOPSUPSPowerValue, which is not imported into Swift.
        case kIOPSBatteryPowerValue, "UPS Power": return .battery
        default: return nil
        }
    }
}

// MARK: - Displays

/// A connected display.
public struct DisplayInfo: Hashable, Sendable {
    /// Stable identifier "vendor:model:serial" (decimal CoreGraphics numbers).
    public var id: String
    /// Localized display name.
    public var name: String

    public init(id: String, name: String) {
        self.id = id
        self.name = name
    }
}

/// Lists connected displays.
public protocol DisplayProbe: Sendable {
    func connectedDisplays() async -> [DisplayInfo]
}

/// `DisplayProbe` backed by `NSScreen` and CoreGraphics display numbers. Thin adapter, not unit-tested.
public struct NSScreenDisplayProbe: DisplayProbe {
    public init() {}

    public func connectedDisplays() async -> [DisplayInfo] {
        await MainActor.run {
            NSScreen.screens.compactMap { screen in
                let key = NSDeviceDescriptionKey("NSScreenNumber")
                guard let number = screen.deviceDescription[key] as? NSNumber else { return nil }
                let display = CGDirectDisplayID(number.uint32Value)
                let id = "\(CGDisplayVendorNumber(display)):\(CGDisplayModelNumber(display)):\(CGDisplaySerialNumber(display))"
                return DisplayInfo(id: id, name: screen.localizedName)
            }
        }
    }
}

// MARK: - Volumes

/// A mounted file-system volume.
public struct MountedVolume: Hashable, Sendable {
    public var name: String
    /// Mount point, e.g. "/Volumes/Backup" or "/".
    public var path: String

    public init(name: String, path: String) {
        self.name = name
        self.path = path
    }
}

/// Lists mounted volumes.
public protocol VolumeProbe: Sendable {
    func mountedVolumes() async -> [MountedVolume]
}

/// `VolumeProbe` backed by `FileManager.mountedVolumeURLs` (hidden volumes skipped).
/// Thin adapter, not unit-tested.
public struct FileManagerVolumeProbe: VolumeProbe {
    public init() {}

    public func mountedVolumes() async -> [MountedVolume] {
        let urls = FileManager.default.mountedVolumeURLs(includingResourceValuesForKeys: [.volumeNameKey],
                                                         options: [.skipHiddenVolumes]) ?? []
        return urls.map { url in
            let name = (try? url.resourceValues(forKeys: [.volumeNameKey]).volumeName) ?? url.lastPathComponent
            return MountedVolume(name: name, path: url.path)
        }
    }
}

// MARK: - USB

/// A connected USB device.
public struct USBDevice: Hashable, Sendable {
    public var vendorID: Int
    public var productID: Int
    /// Product name reported by the device (may be empty).
    public var name: String

    public init(vendorID: Int, productID: Int, name: String) {
        self.vendorID = vendorID
        self.productID = productID
        self.name = name
    }
}

/// Lists connected USB devices.
public protocol USBProbe: Sendable {
    func usbDevices() async -> [USBDevice]
}

/// `USBProbe` backed by the IOKit registry (`IOUSBHostDevice` services). Thin adapter, not unit-tested.
public struct IOKitUSBProbe: USBProbe {
    public init() {}

    public func usbDevices() async -> [USBDevice] {
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOUSBHostDevice"),
                                           &iterator) == KERN_SUCCESS
        else { return [] }
        defer { IOObjectRelease(iterator) }

        var devices: [USBDevice] = []
        while case let service = IOIteratorNext(iterator), service != 0 {
            defer { IOObjectRelease(service) }
            guard let vendor = Self.property(service, "idVendor") as? Int,
                  let product = Self.property(service, "idProduct") as? Int
            else { continue }
            let name = Self.property(service, "USB Product Name") as? String ?? ""
            devices.append(USBDevice(vendorID: vendor, productID: product, name: name))
        }
        return devices
    }

    private static func property(_ service: io_service_t, _ key: String) -> Any? {
        IORegistryEntryCreateCFProperty(service, key as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue()
    }
}

// MARK: - Microphone

/// Reads which processes are capturing microphone input.
public protocol MicrophoneProbe: Sendable {
    /// Bundle IDs of processes whose audio input is running (helpers keep their own IDs, e.g.
    /// `com.tinyspeck.slackmacgap.helper`); `nil` when the audio system cannot be queried.
    func capturingBundleIDs() async -> [String]?
}

/// `MicrophoneProbe` backed by CoreAudio process objects (`kAudioHardwarePropertyProcessObjectList`,
/// macOS 14+). Needs no TCC prompt or entitlement. Process objects with an empty bundle ID are resolved
/// through `NSRunningApplication` by PID; still unresolved ones are dropped. Thin adapter, not unit-tested.
public struct CoreAudioProcessProbe: MicrophoneProbe {
    public init() {}

    public func capturingBundleIDs() async -> [String]? {
        guard let processes = Self.processObjects() else { return nil }
        var bundleIDs: [String] = []
        var unresolvedPIDs: [pid_t] = []
        for process in processes where Self.isRunningInput(process) {
            if let bundleID = Self.bundleID(process), !bundleID.isEmpty {
                bundleIDs.append(bundleID)
            } else if let pid = Self.pid(process) {
                unresolvedPIDs.append(pid)
            }
        }
        if !unresolvedPIDs.isEmpty {
            let pids = unresolvedPIDs
            let resolved = await MainActor.run {
                pids.compactMap { NSRunningApplication(processIdentifier: $0)?.bundleIdentifier }
            }
            bundleIDs.append(contentsOf: resolved.filter { !$0.isEmpty })
        }
        return bundleIDs
    }

    /// Every CoreAudio process object; `nil` when the HAL query fails.
    private static func processObjects() -> [AudioObjectID]? {
        let system = AudioObjectID(kAudioObjectSystemObject)
        var address = address(kAudioHardwarePropertyProcessObjectList)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(system, &address, 0, nil, &size) == noErr else { return nil }
        guard size > 0 else { return [] }
        var ids = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(system, &address, 0, nil, &size, &ids) == noErr else { return nil }
        // The list may shrink between the two calls; keep only what was written.
        return Array(ids.prefix(Int(size) / MemoryLayout<AudioObjectID>.size))
    }

    private static func address(_ selector: AudioObjectPropertySelector) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal,
                                   mElement: kAudioObjectPropertyElementMain)
    }

    private static func isRunningInput(_ process: AudioObjectID) -> Bool {
        var address = address(kAudioProcessPropertyIsRunningInput)
        var value: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        return AudioObjectGetPropertyData(process, &address, 0, nil, &size, &value) == noErr && value != 0
    }

    private static func pid(_ process: AudioObjectID) -> pid_t? {
        var address = address(kAudioProcessPropertyPID)
        var value: pid_t = 0
        var size = UInt32(MemoryLayout<pid_t>.size)
        guard AudioObjectGetPropertyData(process, &address, 0, nil, &size, &value) == noErr, value > 0
        else { return nil }
        return value
    }

    private static func bundleID(_ process: AudioObjectID) -> String? {
        var address = address(kAudioProcessPropertyBundleID)
        var value: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        let status = withUnsafeMutablePointer(to: &value) { pointer in
            AudioObjectGetPropertyData(process, &address, 0, nil, &size, pointer)
        }
        guard status == noErr, let value else { return nil }
        return value.takeRetainedValue() as String
    }
}

// MARK: - Audio output

/// An audio device.
public struct AudioDevice: Hashable, Sendable {
    /// CoreAudio device UID (persistent across reboots).
    public var uid: String
    public var name: String

    public init(uid: String, name: String) {
        self.uid = uid
        self.name = name
    }
}

/// Reads the default audio output device and the available output devices.
public protocol AudioOutputProbe: Sendable {
    /// `nil` when there is no default output device.
    func defaultOutputDevice() async -> AudioDevice?
    /// Every device with at least one output stream.
    func outputDevices() async -> [AudioDevice]
}

/// `AudioOutputProbe` backed by the CoreAudio HAL. Thin adapter, not unit-tested.
public struct CoreAudioOutputProbe: AudioOutputProbe {
    public init() {}

    public func defaultOutputDevice() async -> AudioDevice? {
        var address = Self.address(kAudioHardwarePropertyDefaultOutputDevice)
        var deviceID = AudioObjectID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil,
                                         &size, &deviceID) == noErr,
              deviceID != kAudioObjectUnknown
        else { return nil }
        return Self.device(deviceID)
    }

    public func outputDevices() async -> [AudioDevice] {
        let system = AudioObjectID(kAudioObjectSystemObject)
        var address = Self.address(kAudioHardwarePropertyDevices)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(system, &address, 0, nil, &size) == noErr, size > 0 else { return [] }
        var ids = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(system, &address, 0, nil, &size, &ids) == noErr else { return [] }
        return ids.filter(Self.hasOutput).compactMap(Self.device)
    }

    private static func address(_ selector: AudioObjectPropertySelector,
                                scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal)
        -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain)
    }

    private static func hasOutput(_ id: AudioObjectID) -> Bool {
        var address = address(kAudioDevicePropertyStreams, scope: kAudioObjectPropertyScopeOutput)
        var size: UInt32 = 0
        return AudioObjectGetPropertyDataSize(id, &address, 0, nil, &size) == noErr && size > 0
    }

    private static func device(_ id: AudioObjectID) -> AudioDevice? {
        guard let name = string(id, kAudioObjectPropertyName) else { return nil }
        return AudioDevice(uid: string(id, kAudioDevicePropertyDeviceUID) ?? "", name: name)
    }

    private static func string(_ id: AudioObjectID, _ selector: AudioObjectPropertySelector) -> String? {
        var address = address(selector)
        var value: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        let status = withUnsafeMutablePointer(to: &value) { pointer in
            AudioObjectGetPropertyData(id, &address, 0, nil, &size, pointer)
        }
        guard status == noErr, let value else { return nil }
        return value.takeRetainedValue() as String
    }
}
