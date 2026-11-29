// Based on NotchBar (https://github.com/srisanthosh/NotchBar), GPLv3.
// Original copyright remains with the NotchBar authors. Notch DJ changes are under the same license.
import CoreMediaIO
import Foundation

/// Whether any camera on this Mac is in use, via CoreMediaIO's device-running flag.
/// Needs no camera permission: it only reads the system object list and a boolean property.
@MainActor
final class CameraActivityMonitor {
    private(set) var isOn = false
    var onChange: (@MainActor () -> Void)?

    private var started = false
    private var watched: Set<CMIOObjectID> = []
    private var pending: DispatchWorkItem?

    private static var deviceListAddress = CMIOObjectPropertyAddress(
        mSelector: CMIOObjectPropertySelector(kCMIOHardwarePropertyDevices),
        mScope: CMIOObjectPropertyScope(kCMIOObjectPropertyScopeGlobal),
        mElement: CMIOObjectPropertyElement(kCMIOObjectPropertyElementMain))
    private static var runningAddress = CMIOObjectPropertyAddress(
        mSelector: CMIOObjectPropertySelector(kCMIODevicePropertyDeviceIsRunningSomewhere),
        mScope: CMIOObjectPropertyScope(kCMIOObjectPropertyScopeWildcard),
        mElement: CMIOObjectPropertyElement(kCMIOObjectPropertyElementMain))

    private lazy var changed: CMIOObjectPropertyListenerBlock = { [weak self] _, _ in
        DispatchQueue.main.async { MainActor.assumeIsolated { self?.schedule() } }
    }

    func start() {
        guard !started else { return }
        started = true
        let system = CMIOObjectID(kCMIOObjectSystemObject)
        var list = Self.deviceListAddress
        CMIOObjectAddPropertyListenerBlock(system, &list, .main) { [weak self] _, _ in
            MainActor.assumeIsolated {
                self?.watchDevices()
                self?.schedule()
            }
        }
        watchDevices()
        evaluate()
    }

    private func watchDevices() {
        let current = Set(devices())
        var running = Self.runningAddress
        for id in current.subtracting(watched) {
            CMIOObjectAddPropertyListenerBlock(id, &running, .main, changed)
        }
        watched = current
    }

    private func schedule() {
        pending?.cancel()
        let work = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated { self?.evaluate() }
        }
        pending = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25, execute: work)
    }

    private func evaluate() {
        let on = devices().contains(where: Self.isRunning)
        guard on != isOn else { return }
        isOn = on
        onChange?()
    }

    private func devices() -> [CMIOObjectID] {
        var address = Self.deviceListAddress
        var size: UInt32 = 0
        guard CMIOObjectGetPropertyDataSize(CMIOObjectID(kCMIOObjectSystemObject), &address, 0, nil, &size) == 0,
              size > 0 else { return [] }
        let count = Int(size) / MemoryLayout<CMIOObjectID>.size
        var ids = [CMIOObjectID](repeating: 0, count: count)
        var dataUsed: UInt32 = 0
        guard CMIOObjectGetPropertyData(CMIOObjectID(kCMIOObjectSystemObject), &address, 0, nil, size, &dataUsed, &ids) == 0
        else { return [] }
        return ids
    }

    private static func isRunning(_ id: CMIOObjectID) -> Bool {
        var address = runningAddress
        var value: UInt32 = 0
        var used: UInt32 = 0
        let size = UInt32(MemoryLayout<UInt32>.size)
        guard CMIOObjectGetPropertyData(id, &address, 0, nil, size, &used, &value) == 0 else { return false }
        return value != 0
    }
}
