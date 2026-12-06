import Foundation

public nonisolated enum DeviceConditions {

    public static var isThermallyConstrained: Bool {
        #if canImport(Darwin)
        let state = ProcessInfo.processInfo.thermalState
        return state == .serious || state == .critical
        #else
        return false
        #endif
    }

    public static var isLowPowerModeEnabled: Bool {
        #if canImport(Darwin)
        ProcessInfo.processInfo.isLowPowerModeEnabled
        #else
        false
        #endif
    }

    public static var allowsAutomaticHeavyWork: Bool {
        !isThermallyConstrained && !isLowPowerModeEnabled
    }
}
