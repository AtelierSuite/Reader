import Foundation

public nonisolated enum DeviceConditions {

    public static var isThermallyConstrained: Bool {
        let state = ProcessInfo.processInfo.thermalState
        return state == .serious || state == .critical
    }

    public static var allowsAutomaticHeavyWork: Bool {
        !isThermallyConstrained && !ProcessInfo.processInfo.isLowPowerModeEnabled
    }
}
