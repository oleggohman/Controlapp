import Foundation

/// Holds every evidence source and answers rule matches for the confidence engine.
@MainActor
public final class SourceRegistry {
    public private(set) var sources: [any EvidenceSource] = []

    public init(sources: [any EvidenceSource] = []) {
        for source in sources {
            register(source)
        }
    }

    /// Adds `source`, replacing any source with the same ID.
    public func register(_ source: any EvidenceSource) {
        if let index = sources.firstIndex(where: { $0.id == source.id }) {
            sources[index] = source
        } else {
            sources.append(source)
        }
    }

    /// IDs of all registered sources (e.g. to enable everything on first launch).
    public var allSourceIDs: Set<SourceID> {
        Set(sources.map(\.id))
    }

    public func source(id: SourceID) -> (any EvidenceSource)? {
        sources.first { $0.id == id }
    }

    /// The source evaluating `ruleType`; the first registered wins if several claim it.
    public func source(for ruleType: RuleType) -> (any EvidenceSource)? {
        sources.first { $0.ruleTypes.contains(ruleType) }
    }

    /// Why a rule could not be evaluated.
    public enum UnknownReason: Hashable, Sendable {
        /// No registered source handles the rule type.
        case noSource
        /// The source handling the rule type is not enabled.
        case sourceDisabled
        /// The source has no data yet (or the hardware/service is absent).
        case noData
        /// The source lacks a permission; carries the source's human-readable reason.
        case unauthorized(String)
        /// The rule has no objects.
        case noObjects
        /// None of the objects matched and at least one gave no definite answer.
        case noDefiniteAnswer
    }

    /// Outcome of evaluating one rule (before `negate`).
    public enum RuleEvaluation: Hashable, Sendable {
        case result(Bool)
        case unknown(UnknownReason)
    }

    /// Evaluates `rule` (before `negate`) and says why when there is no definite answer.
    public func evaluate(_ rule: Rule, enabledSources: Set<SourceID>) -> RuleEvaluation {
        guard let source = source(for: rule.type) else { return .unknown(.noSource) }
        guard enabledSources.contains(source.id) else { return .unknown(.sourceDisabled) }
        switch source.status {
        case .ok: break
        case .noData: return .unknown(.noData)
        case .unauthorized(let reason): return .unknown(.unauthorized(reason))
        }
        guard !rule.objects.isEmpty else { return .unknown(.noObjects) }
        guard let result = Self.anyMatch(rule.objects, { source.matches(object: $0, type: rule.type) }) else {
            return .unknown(.noDefiniteAnswer)
        }
        return .result(result)
    }

    /// Evaluates `rule` (before `negate`): it matches when ANY of its objects matches (see `anyMatch`).
    /// `nil` when no source handles the type, the source is disabled, its status is not `.ok`, or the
    /// objects give no definite answer (see `evaluate` for the reason).
    public func match(_ rule: Rule, enabledSources: Set<SourceID>) -> Bool? {
        if case .result(let result) = evaluate(rule, enabledSources: enabledSources) {
            return result
        }
        return nil
    }

    /// Kleene OR over the per-object results: any `true` → `true`; else any `nil` → `nil`; else `false`.
    /// An empty list cannot be evaluated → `nil`.
    public static func anyMatch(
        _ objects: [[String: String]], _ matches: ([String: String]) -> Bool?
    ) -> Bool? {
        var unknown = objects.isEmpty
        for object in objects {
            switch matches(object) {
            case true?: return true
            case nil: unknown = true
            case false?: break
            }
        }
        return unknown ? nil : false
    }

    /// `match` bound to `enabledSources`, shaped for `ConfidenceEngine.guesses(rules:isMatch:tree:)`.
    public func isMatch(enabledSources: Set<SourceID>) -> (Rule) -> Bool? {
        { rule in self.match(rule, enabledSources: enabledSources) }
    }

    /// Starts enabled sources and stops the rest.
    public func start(enabledSources: Set<SourceID>) {
        for source in sources {
            if enabledSources.contains(source.id) {
                source.start()
            } else {
                source.stop()
            }
        }
    }

    public func stopAll() {
        for source in sources {
            source.stop()
        }
    }

    /// Refreshes enabled sources concurrently, so one slow source (a shell script, a ping) does not delay
    /// the others. Returns when all have finished.
    public func refresh(enabledSources: Set<SourceID>) async {
        // Main-actor tasks rather than a task group: sources are not Sendable. They interleave at their
        // suspension points, which is where the slow off-main work happens.
        let refreshes = sources.filter { enabledSources.contains($0.id) }.map { source in
            Task { await source.refresh() }
        }
        for refresh in refreshes {
            await refresh.value
        }
    }

    public func rulesDidChange(_ rules: [Rule]) {
        for source in sources {
            source.rulesDidChange(rules)
        }
    }

    /// The sources that need no system permissions or hardware access.
    public static func logicSources(
        runner: any CommandRunner = ProcessCommandRunner(),
        prober: (any HostProber)? = nil
    ) -> [any EvidenceSource] {
        [
            TimeOfDaySource(),
            ContextEvidenceSource(),
            ShellScriptSource(runner: runner),
            HostAvailabilitySource(prober: prober ?? PingHostProber(runner: runner)),
        ]
    }

    /// The sources that read system state. Probes default to the real CoreWLAN / CoreLocation /
    /// getifaddrs / NSWorkspace / IOKit / NSScreen / FileManager / CoreAudio adapters; tests inject fakes.
    public static func systemSources(
        wifiProbe: (any WiFiProbe)? = nil,
        locationAuthorizer: (any LocationAuthorizer)? = nil,
        interfaceProbe: (any InterfaceProbe)? = nil,
        workspaceProbe: (any WorkspaceProbe)? = nil,
        powerProbe: (any PowerProbe)? = nil,
        displayProbe: (any DisplayProbe)? = nil,
        volumeProbe: (any VolumeProbe)? = nil,
        usbProbe: (any USBProbe)? = nil,
        audioOutputProbe: (any AudioOutputProbe)? = nil,
        microphoneProbe: (any MicrophoneProbe)? = nil
    ) -> [any EvidenceSource] {
        let workspace = workspaceProbe ?? NSWorkspaceProbe()
        return [
            WiFiSource(probe: wifiProbe ?? CoreWLANWiFiProbe(),
                       authorizer: locationAuthorizer ?? CoreLocationAuthorizer()),
            IPAddressSource(probe: interfaceProbe ?? GetifaddrsInterfaceProbe()),
            RunningApplicationSource(probe: workspace),
            ActiveApplicationSource(probe: workspace),
            PowerSource(probe: powerProbe ?? IOPSPowerProbe()),
            MonitorSource(probe: displayProbe ?? NSScreenDisplayProbe()),
            MountedVolumeSource(probe: volumeProbe ?? FileManagerVolumeProbe()),
            USBSource(probe: usbProbe ?? IOKitUSBProbe()),
            AudioOutputSource(probe: audioOutputProbe ?? CoreAudioOutputProbe()),
            MicrophoneSource(probe: microphoneProbe ?? CoreAudioProcessProbe(), workspaceProbe: workspace),
        ]
    }
}
