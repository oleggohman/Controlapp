import Foundation
import Testing
@testable import ControlAppKit

// MARK: - Fakes

/// Thread-safe box for canned probe values that tests change between refreshes.
final class Canned<Value: Sendable>: @unchecked Sendable {
    private let lock = NSLock()
    private var _value: Value

    init(_ value: Value) {
        _value = value
    }

    var value: Value {
        get { lock.withLock { _value } }
        set { lock.withLock { _value = newValue } }
    }
}

/// `state == nil` means the power source cannot be determined.
final class FakePowerProbe: PowerProbe, @unchecked Sendable {
    let canned: Canned<PowerSourceState?>
    init(_ state: PowerSourceState?) { canned = Canned(state) }
    var state: PowerSourceState? {
        get { canned.value }
        set { canned.value = newValue }
    }
    func powerSource() async -> PowerSourceState? { canned.value }
}

final class FakeDisplayProbe: DisplayProbe, @unchecked Sendable {
    let canned: Canned<[DisplayInfo]>
    init(_ displays: [DisplayInfo]) { canned = Canned(displays) }
    var displays: [DisplayInfo] {
        get { canned.value }
        set { canned.value = newValue }
    }
    func connectedDisplays() async -> [DisplayInfo] { canned.value }
}

final class FakeVolumeProbe: VolumeProbe, @unchecked Sendable {
    let canned: Canned<[MountedVolume]>
    init(_ volumes: [MountedVolume]) { canned = Canned(volumes) }
    var volumes: [MountedVolume] {
        get { canned.value }
        set { canned.value = newValue }
    }
    func mountedVolumes() async -> [MountedVolume] { canned.value }
}

final class FakeUSBProbe: USBProbe, @unchecked Sendable {
    let canned: Canned<[USBDevice]>
    init(_ devices: [USBDevice]) { canned = Canned(devices) }
    var devices: [USBDevice] {
        get { canned.value }
        set { canned.value = newValue }
    }
    func usbDevices() async -> [USBDevice] { canned.value }
}

final class FakeAudioProbe: AudioOutputProbe, @unchecked Sendable {
    let current: Canned<AudioDevice?>
    let all: Canned<[AudioDevice]>
    init(current: AudioDevice?, all: [AudioDevice] = []) {
        self.current = Canned(current)
        self.all = Canned(all)
    }
    func defaultOutputDevice() async -> AudioDevice? { current.value }
    func outputDevices() async -> [AudioDevice] { all.value }
}

private func rule(_ type: RuleType, _ parameter: [String: String]) -> Rule {
    Rule(type: type, objects: [parameter], contextID: UUID())
}

// MARK: - Power

@Suite("Power source")
@MainActor
struct PowerSourceTests {
    @Test("AC vs battery")
    func acVsBattery() async {
        let probe = FakePowerProbe(.ac)
        let power = PowerSource(probe: probe)
        await power.refresh()
        #expect(power.status == .ok)
        #expect(power.matches(rule(.power, ["source": "ac"])) == true)
        #expect(power.matches(rule(.power, ["source": "battery"])) == false)

        probe.state = .battery
        await power.refresh()
        #expect(power.matches(rule(.power, ["source": " Battery "])) == true)
        #expect(power.matches(rule(.power, ["source": "AC"])) == false)
    }

    @Test("No data before refresh or when unknown; bad parameters cannot be evaluated")
    func noData() async {
        let probe = FakePowerProbe(nil)
        let power = PowerSource(probe: probe)
        #expect(power.status == .noData)
        await power.refresh()
        #expect(power.status == .noData)
        #expect(power.matches(rule(.power, ["source": "ac"])) == nil)

        probe.state = .ac
        await power.refresh()
        #expect(power.matches(rule(.power, ["source": "solar"])) == nil)
        #expect(power.matches(rule(.power, [:])) == nil)
        #expect(power.matches(rule(.monitor, ["source": "ac"])) == nil)
        power.stop()
        #expect(power.status == .noData)
    }

    @Test("Suggestions offer both power sources")
    func suggestions() {
        let power = PowerSource(probe: FakePowerProbe(.ac))
        #expect(power.suggestions().map { $0.parameter["source"] } == ["ac", "battery"])
        #expect(power.suggestions().allSatisfy { $0.type == .power && !$0.description.isEmpty })
    }
}

// MARK: - Monitor

@Suite("Monitor source")
@MainActor
struct MonitorSourceTests {
    let builtIn = DisplayInfo(id: "1552:41001:0", name: "Built-in Retina Display")
    let studio = DisplayInfo(id: "1552:44831:12345", name: "Studio Display")

    @Test("Matches by name (case-insensitive) or by ID")
    func match() async {
        let probe = FakeDisplayProbe([builtIn, studio])
        let monitor = MonitorSource(probe: probe)
        await monitor.refresh()
        #expect(monitor.status == .ok)
        #expect(monitor.matches(rule(.monitor, ["name": "studio display"])) == true)
        #expect(monitor.matches(rule(.monitor, ["id": "1552:44831:12345"])) == true)
        #expect(monitor.matches(rule(.monitor, ["name": "LG UltraFine"])) == false)
        #expect(monitor.matches(rule(.monitor, ["id": "1:2:3"])) == false)
    }

    @Test("Name and ID together must both match the same display")
    func both() async {
        let monitor = MonitorSource(probe: FakeDisplayProbe([builtIn, studio]))
        await monitor.refresh()
        #expect(monitor.matches(rule(.monitor, ["name": "Studio Display", "id": "1552:44831:12345"])) == true)
        #expect(monitor.matches(rule(.monitor, ["name": "Studio Display", "id": "1552:41001:0"])) == false)
        // An empty parameter is ignored.
        #expect(monitor.matches(rule(.monitor, ["name": "Studio Display", "id": " "])) == true)
    }

    @Test("Disconnect is seen on refresh; no data before refresh; no parameters cannot be evaluated")
    func refreshAndNoData() async {
        let probe = FakeDisplayProbe([builtIn, studio])
        let monitor = MonitorSource(probe: probe)
        #expect(monitor.status == .noData)
        #expect(monitor.matches(rule(.monitor, ["name": "Studio Display"])) == nil)
        await monitor.refresh()
        #expect(monitor.matches(rule(.monitor, [:])) == nil)
        #expect(monitor.matches(rule(.monitor, ["name": ""])) == nil)
        probe.displays = [builtIn]
        await monitor.refresh()
        #expect(monitor.matches(rule(.monitor, ["name": "Studio Display"])) == false)
        monitor.stop()
        #expect(monitor.status == .noData)
    }

    @Test("Suggestions offer each connected display by name and ID")
    func suggestions() async {
        let monitor = MonitorSource(probe: FakeDisplayProbe([studio, builtIn]))
        await monitor.refresh()
        let suggestions = monitor.suggestions()
        #expect(suggestions.map { $0.parameter["name"] } == ["Built-in Retina Display", "Studio Display"])
        #expect(suggestions.map { $0.parameter["id"] } == ["1552:41001:0", "1552:44831:12345"])
        #expect(suggestions.allSatisfy { $0.type == .monitor })
    }
}

// MARK: - Mounted volume

@Suite("Mounted volume source")
@MainActor
struct MountedVolumeSourceTests {
    let backup = MountedVolume(name: "Backup", path: "/Volumes/Backup")
    let root = MountedVolume(name: "Macintosh HD", path: "/")

    @Test("Matches a mounted volume by name, case-insensitively")
    func match() async {
        let probe = FakeVolumeProbe([root, backup])
        let volumes = MountedVolumeSource(probe: probe)
        await volumes.refresh()
        #expect(volumes.status == .ok)
        #expect(volumes.matches(rule(.mountedVolume, ["name": "Backup"])) == true)
        #expect(volumes.matches(rule(.mountedVolume, ["name": " backup "])) == true)
        #expect(volumes.matches(rule(.mountedVolume, ["name": "Photos"])) == false)

        probe.volumes = [root]
        await volumes.refresh()
        #expect(volumes.matches(rule(.mountedVolume, ["name": "Backup"])) == false)
    }

    @Test("No data before refresh; bad parameters cannot be evaluated")
    func noData() async {
        let volumes = MountedVolumeSource(probe: FakeVolumeProbe([backup]))
        #expect(volumes.status == .noData)
        #expect(volumes.matches(rule(.mountedVolume, ["name": "Backup"])) == nil)
        await volumes.refresh()
        #expect(volumes.matches(rule(.mountedVolume, [:])) == nil)
        #expect(volumes.matches(rule(.mountedVolume, ["name": "  "])) == nil)
        volumes.stop()
        #expect(volumes.status == .noData)
    }

    @Test("Suggestions offer each mounted volume except the root volume")
    func suggestions() async {
        let volumes = MountedVolumeSource(probe: FakeVolumeProbe([root, backup]))
        await volumes.refresh()
        #expect(volumes.suggestions().map { $0.parameter["name"] } == ["Backup"])
        #expect(volumes.suggestions().allSatisfy { $0.type == .mountedVolume })
    }
}

// MARK: - USB

@Suite("USB source")
@MainActor
struct USBSourceTests {
    let keyboard = USBDevice(vendorID: 0x05AC, productID: 0x024F, name: "Magic Keyboard")
    let hub = USBDevice(vendorID: 0x2109, productID: 0x2817, name: "USB2.0 Hub")

    @Test("Matches vendor and product ID, hex (0x) or decimal")
    func match() async {
        let usb = USBSource(probe: FakeUSBProbe([keyboard, hub]))
        await usb.refresh()
        #expect(usb.status == .ok)
        #expect(usb.matches(rule(.usbDevice, ["vendorID": "0x05ac", "productID": "0x024F"])) == true)
        #expect(usb.matches(rule(.usbDevice, ["vendorID": "1452", "productID": "591"])) == true)
        #expect(usb.matches(rule(.usbDevice, ["vendorID": "0x05ac", "productID": "0x2817"])) == false)
        #expect(usb.matches(rule(.usbDevice, ["vendorID": "0x1234", "productID": "0x024f"])) == false)
    }

    @Test("Without a product ID any device of the vendor matches")
    func vendorOnly() async {
        let usb = USBSource(probe: FakeUSBProbe([keyboard]))
        await usb.refresh()
        #expect(usb.matches(rule(.usbDevice, ["vendorID": "0x05AC"])) == true)
        #expect(usb.matches(rule(.usbDevice, ["vendorID": "0x05AC", "productID": ""])) == true)
        #expect(usb.matches(rule(.usbDevice, ["vendorID": "0x2109"])) == false)
    }

    @Test("Unplug is seen on refresh; no data before refresh; bad IDs cannot be evaluated")
    func noDataAndBadParameters() async {
        let probe = FakeUSBProbe([keyboard])
        let usb = USBSource(probe: probe)
        #expect(usb.status == .noData)
        #expect(usb.matches(rule(.usbDevice, ["vendorID": "0x05ac"])) == nil)
        await usb.refresh()
        #expect(usb.matches(rule(.usbDevice, [:])) == nil)
        #expect(usb.matches(rule(.usbDevice, ["vendorID": "apple"])) == nil)
        #expect(usb.matches(rule(.usbDevice, ["vendorID": "0x05ac", "productID": "0xZZ"])) == nil)
        #expect(usb.matches(rule(.usbDevice, ["productID": "0x024f"])) == nil)
        probe.devices = []
        await usb.refresh()
        #expect(usb.matches(rule(.usbDevice, ["vendorID": "0x05ac"])) == false)
        usb.stop()
        #expect(usb.status == .noData)
    }

    @Test("Suggestions offer each device with 0x-prefixed IDs, deduplicated, sorted by name")
    func suggestions() async {
        let usb = USBSource(probe: FakeUSBProbe([hub, keyboard, hub]))
        await usb.refresh()
        let suggestions = usb.suggestions()
        #expect(suggestions.map { $0.parameter["vendorID"] } == ["0x05ac", "0x2109"])
        #expect(suggestions.map { $0.parameter["productID"] } == ["0x024f", "0x2817"])
        #expect(suggestions.first?.description.contains("Magic Keyboard") == true)
    }
}

// MARK: - Audio output

@Suite("Audio output source")
@MainActor
struct AudioOutputSourceTests {
    let speakers = AudioDevice(uid: "BuiltInSpeakerDevice", name: "MacBook Pro Speakers")
    let airpods = AudioDevice(uid: "AA-BB-CC:output", name: "AirPods Pro")

    @Test("Matches the default output device by name, case-insensitively")
    func match() async {
        let probe = FakeAudioProbe(current: airpods, all: [speakers, airpods])
        let audio = AudioOutputSource(probe: probe)
        await audio.refresh()
        #expect(audio.status == .ok)
        #expect(audio.matches(rule(.audioOutput, ["name": "airpods pro"])) == true)
        #expect(audio.matches(rule(.audioOutput, ["name": "MacBook Pro Speakers"])) == false)

        probe.current.value = speakers
        await audio.refresh()
        #expect(audio.matches(rule(.audioOutput, ["name": "AirPods Pro"])) == false)
        #expect(audio.matches(rule(.audioOutput, ["name": "MacBook Pro Speakers"])) == true)
    }

    @Test("No default device: no data; bad parameters cannot be evaluated")
    func noData() async {
        let probe = FakeAudioProbe(current: nil, all: [])
        let audio = AudioOutputSource(probe: probe)
        #expect(audio.status == .noData)
        await audio.refresh()
        #expect(audio.status == .noData)
        #expect(audio.matches(rule(.audioOutput, ["name": "AirPods Pro"])) == nil)

        probe.current.value = speakers
        await audio.refresh()
        #expect(audio.matches(rule(.audioOutput, [:])) == nil)
        #expect(audio.matches(rule(.audioOutput, ["name": ""])) == nil)
        audio.stop()
        #expect(audio.status == .noData)
    }

    @Test("Suggestions offer every output device, deduplicated, sorted by name")
    func suggestions() async {
        let audio = AudioOutputSource(probe: FakeAudioProbe(current: speakers, all: [speakers, airpods, speakers]))
        await audio.refresh()
        #expect(audio.suggestions().map { $0.parameter["name"] } == ["AirPods Pro", "MacBook Pro Speakers"])
        #expect(audio.suggestions().allSatisfy { $0.type == .audioOutput })
    }
}

// MARK: - Registry factory

/// System-source factory arguments with every probe faked.
@MainActor
func fakeSystemSources(
    wifiProbe: FakeWiFiProbe = FakeWiFiProbe(current: []),
    interfaceProbe: FakeInterfaceProbe = FakeInterfaceProbe([]),
    workspaceProbe: FakeWorkspaceProbe = FakeWorkspaceProbe(running: []),
    powerProbe: FakePowerProbe = FakePowerProbe(.ac),
    displayProbe: FakeDisplayProbe = FakeDisplayProbe([]),
    volumeProbe: FakeVolumeProbe = FakeVolumeProbe([]),
    usbProbe: FakeUSBProbe = FakeUSBProbe([]),
    audioProbe: FakeAudioProbe = FakeAudioProbe(current: nil),
    microphoneProbe: FakeMicrophoneProbe = FakeMicrophoneProbe(capturing: [])
) -> [any EvidenceSource] {
    SourceRegistry.systemSources(
        wifiProbe: wifiProbe,
        locationAuthorizer: FakeLocationAuthorizer(.authorized),
        interfaceProbe: interfaceProbe,
        workspaceProbe: workspaceProbe,
        powerProbe: powerProbe,
        displayProbe: displayProbe,
        volumeProbe: volumeProbe,
        usbProbe: usbProbe,
        audioOutputProbe: audioProbe,
        microphoneProbe: microphoneProbe
    )
}

@Suite("Hardware sources in the system factory")
@MainActor
struct HardwareSourcesFactoryTests {
    @Test("Factory registers every hardware source with the injected probes")
    func factory() async {
        let registry = SourceRegistry(sources: fakeSystemSources(
            powerProbe: FakePowerProbe(.battery),
            displayProbe: FakeDisplayProbe([DisplayInfo(id: "1:2:3", name: "Dell U2720Q")]),
            volumeProbe: FakeVolumeProbe([MountedVolume(name: "Backup", path: "/Volumes/Backup")]),
            usbProbe: FakeUSBProbe([USBDevice(vendorID: 0x05AC, productID: 0x024F, name: "Magic Keyboard")]),
            audioProbe: FakeAudioProbe(current: AudioDevice(uid: "x", name: "AirPods Pro")),
            microphoneProbe: FakeMicrophoneProbe(capturing: ["com.tinyspeck.slackmacgap.helper"])
        ))
        let expected: Set<SourceID> = [.power, .monitor, .mountedVolume, .usb, .audioOutput, .microphone]
        #expect(registry.allSourceIDs.isSuperset(of: expected))
        #expect(registry.source(for: .power)?.id == .power)
        #expect(registry.source(for: .monitor)?.id == .monitor)
        #expect(registry.source(for: .mountedVolume)?.id == .mountedVolume)
        #expect(registry.source(for: .usbDevice)?.id == .usb)
        #expect(registry.source(for: .audioOutput)?.id == .audioOutput)
        #expect(registry.source(for: .microphoneInUse)?.id == .microphone)

        await registry.refresh(enabledSources: registry.allSourceIDs)
        let enabled = registry.allSourceIDs
        #expect(registry.match(rule(.power, ["source": "battery"]), enabledSources: enabled) == true)
        #expect(registry.match(rule(.monitor, ["name": "Dell U2720Q"]), enabledSources: enabled) == true)
        #expect(registry.match(rule(.mountedVolume, ["name": "Backup"]), enabledSources: enabled) == true)
        #expect(registry.match(rule(.usbDevice, ["vendorID": "0x05ac"]), enabledSources: enabled) == true)
        #expect(registry.match(rule(.audioOutput, ["name": "AirPods Pro"]), enabledSources: enabled) == true)
        let microphone = Rule(type: .microphoneInUse,
                              objects: [["bundleID": "us.zoom.xos"], ["bundleID": "com.tinyspeck.slackmacgap"]],
                              contextID: UUID())
        #expect(registry.match(microphone, enabledSources: enabled) == true)
    }
}
