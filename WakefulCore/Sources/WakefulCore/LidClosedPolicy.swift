import Foundation

/// Whether the Mac may stay awake with the lid closed right now.
public struct LidClosedPolicy: Equatable {
    public var enabled = false
    /// Without the agent, a crash would leave a closed Mac awake, so there is no hold.
    public var failsafeReady = false
    public var sessionHolding = false
    /// macOS keeps a closed Mac awake on an external display by itself, so we stay out of it.
    public var externalDisplay = false
    public var onBattery = false
    public var allowOnBattery = false
    public var batteryPercent: Int?
    public var minBattery = DefaultSettings.lidClosedMinBattery
    public var thermalState = ProcessInfo.ThermalState.nominal
    public var heatLimit = DefaultSettings.lidClosedHeatLimit

    public init() {}

    public var allowsHold: Bool {
        guard enabled, failsafeReady, sessionHolding, !externalDisplay else { return false }
        if onBattery {
            guard allowOnBattery, let batteryPercent, batteryPercent >= minBattery else { return false }
        }
        let limit: ProcessInfo.ThermalState? = switch heatLimit {
        case .serious: .serious
        case .critical: .critical
        case .never: nil
        }
        return limit.map { thermalState.rawValue < $0.rawValue } ?? true
    }
}
