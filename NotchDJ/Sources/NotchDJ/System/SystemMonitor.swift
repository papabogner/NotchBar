// Based on NotchBar (https://github.com/srisanthosh/NotchBar), GPLv3.
// Original copyright remains with the NotchBar authors. Notch DJ changes are under the same license.
import AppKit
import Darwin
import Foundation
import IOKit.ps

enum MemoryPressure: Int, Sendable {
    case normal = 1
    case warning = 2
    case critical = 4
    case unknown = 0

    var title: String {
        switch self {
        case .normal: return String(localized: "Normal")
        case .warning: return String(localized: "Warning")
        case .critical: return String(localized: "Critical")
        case .unknown: return String(localized: "Unknown")
        }
    }
}

struct ProcessLoad: Identifiable, Equatable, Sendable {
    var id: Int32 { pid }
    var pid: Int32
    var name: String
    var bundleID: String?
    var cpuPercent: Double
    var memoryBytes: UInt64
}

struct SystemSnapshot: Equatable, Sendable {
    var cpuPercent: Double = 0
    var memoryUsedBytes: UInt64 = 0
    var memoryTotalBytes: UInt64 = 0
    var pressure: MemoryPressure = .unknown
    var thermal: ProcessInfo.ThermalState = .nominal
    var batteryPercent: Int?
    var isCharging: Bool = false
    var watts: Double?
    var topCPU: [ProcessLoad] = []
    var topMemory: [ProcessLoad] = []
    var cpuHistory: [Double] = []
}

/// Featherweight CPU, memory and process glance. Samples at 1 Hz while the SYSTEM tab (or an
/// alert peek) is visible, and every 5 s in the background only when alerts are on.
@MainActor
final class SystemMonitor: ObservableObject {
    @Published private(set) var snapshot = SystemSnapshot()
    @Published private(set) var warning = false

    var onAlert: (@MainActor (NotchPeek) -> Void)?
    weak var prefs: DJPreferences?

    private let sampler = SystemSampler()
    private var loop: Task<Void, Never>?
    private var visible = false
    private var alertsEnabled = false
    private var ignored: Set<String> = []
    private var hotSince: [String: Date] = [:]
    private var memoryAlerted = false
    private let isPreview: Bool
    private let ownPID = ProcessInfo.processInfo.processIdentifier

    init(preview: Bool = false) {
        isPreview = preview
        if preview {
            snapshot = SystemSnapshot(
                cpuPercent: 28, memoryUsedBytes: 12_000_000_000, memoryTotalBytes: 24_000_000_000,
                pressure: .normal, thermal: .nominal, batteryPercent: 72, isCharging: false, watts: 8.4,
                topCPU: [ProcessLoad(pid: 1, name: "Chrome Helper", bundleID: "com.google.Chrome",
                                     cpuPercent: 92, memoryBytes: 800_000_000)],
                topMemory: [], cpuHistory: [12, 18, 22, 28, 24, 30, 28])
        }
    }

    func setVisible(_ visible: Bool, alertsEnabled: Bool) {
        guard !isPreview else { return }
        self.visible = visible
        self.alertsEnabled = alertsEnabled
        restartLoop()
    }

    func ignoreAlert(bundleID: String) {
        ignored.insert(bundleID)
        hotSince.removeValue(forKey: bundleID)
        warning = !hotSince.isEmpty
    }

    func quit(bundleID: String, force: Bool) {
        let apps = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID)
        for app in apps where app.processIdentifier != ownPID {
            if force {
                app.forceTerminate()
            } else {
                app.terminate()
            }
        }
    }

    func quit(pid: Int32, force: Bool) {
        guard pid != ownPID else { return }
        if let app = NSRunningApplication(processIdentifier: pid) {
            if force { app.forceTerminate() } else { app.terminate() }
            return
        }
        kill(pid, force ? SIGKILL : SIGTERM)
    }

    private func restartLoop() {
        loop?.cancel()
        loop = nil
        let needsBackground = alertsEnabled
        let needsFast = visible
        guard needsFast || needsBackground else { return }
        let monitor = self
        loop = Task { @MainActor in
            while !Task.isCancelled {
                let snap = await monitor.sampler.sample(limit: 5)
                monitor.apply(snap)
                let delay: Duration = monitor.visible ? .seconds(1) : .seconds(5)
                try? await Task.sleep(for: delay, tolerance: .milliseconds(300))
            }
        }
    }

    private func apply(_ snap: SystemSnapshot) {
        var next = snap
        next.topCPU = next.topCPU.map(enrich)
        next.topMemory = next.topMemory.map(enrich)
        var history = snapshot.cpuHistory
        history.append(snap.cpuPercent)
        if history.count > 30 { history.removeFirst(history.count - 30) }
        next.cpuHistory = history
        snapshot = next
        evaluateAlerts(next)
    }

    private func enrich(_ process: ProcessLoad) -> ProcessLoad {
        var copy = process
        if let app = NSRunningApplication(processIdentifier: process.pid) {
            if let name = app.localizedName { copy.name = name }
            copy.bundleID = app.bundleIdentifier
        }
        return copy
    }

    private func evaluateAlerts(_ snap: SystemSnapshot) {
        guard let prefs, alertsEnabled else {
            warning = false
            return
        }
        let threshold = Double(prefs.cpuAlertPercent)
        let hold = TimeInterval(prefs.cpuAlertSeconds)
        let now = Date()
        var stillHot: Set<String> = []
        for process in snap.topCPU where process.cpuPercent >= threshold {
            let key = process.bundleID ?? "pid:\(process.pid)"
            if ignored.contains(key) { continue }
            if process.pid == ownPID { continue }
            stillHot.insert(key)
            if hotSince[key] == nil { hotSince[key] = now }
            if let since = hotSince[key], now.timeIntervalSince(since) >= hold {
                hotSince[key] = now.addingTimeInterval(hold) // re-arm
                let title = process.name
                let subtitle = String(localized: "\(Int(process.cpuPercent.rounded()))% CPU")
                onAlert?(NotchPeek(kind: .alert, title: title, subtitle: subtitle,
                                   symbol: "flame.fill", bundleID: process.bundleID,
                                   actions: process.bundleID == nil ? [.ignore] : [.quit, .ignore]))
            }
        }
        for key in hotSince.keys where !stillHot.contains(key) {
            hotSince.removeValue(forKey: key)
        }
        if prefs.memoryPressureAlerts, snap.pressure == .critical {
            if !memoryAlerted {
                memoryAlerted = true
                onAlert?(NotchPeek(kind: .alert, title: String(localized: "Memory pressure"),
                                   subtitle: String(localized: "Critical"), symbol: "memorychip",
                                   actions: [.openSystem, .ignore]))
            }
        } else {
            memoryAlerted = false
        }
        warning = !hotSince.isEmpty || snap.pressure == .critical
    }
}

/// Off-main sampling of host and process stats. Only same-user processes are readable without root.
actor SystemSampler {
    private var previousCPU: host_cpu_load_info?
    private var previousProc: [Int32: (UInt64, Date)] = [:]
    private var timebase: mach_timebase_info_data_t = {
        var info = mach_timebase_info_data_t()
        mach_timebase_info(&info)
        return info
    }()
    private let host = mach_host_self()
    private let ownPID = ProcessInfo.processInfo.processIdentifier
    private let ownUID = getuid()

    func sample(limit: Int) -> SystemSnapshot {
        var snap = SystemSnapshot()
        snap.cpuPercent = cpu()
        let mem = memory()
        snap.memoryUsedBytes = mem.used
        snap.memoryTotalBytes = mem.total
        snap.pressure = pressure()
        snap.thermal = ProcessInfo.processInfo.thermalState
        let battery = batteryInfo()
        snap.batteryPercent = battery.percent
        snap.isCharging = battery.charging
        snap.watts = battery.watts
        let processes = listProcesses()
        snap.topCPU = Array(processes.sorted { $0.cpuPercent > $1.cpuPercent }.prefix(limit))
        snap.topMemory = Array(processes.sorted { $0.memoryBytes > $1.memoryBytes }.prefix(limit))
        return snap
    }

    private func cpu() -> Double {
        var count = mach_msg_type_number_t(MemoryLayout<host_cpu_load_info_data_t>.size / MemoryLayout<integer_t>.size)
        var info = host_cpu_load_info()
        let result = withUnsafeMutablePointer(to: &info) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { ticks in
                host_statistics(host, HOST_CPU_LOAD_INFO, ticks, &count)
            }
        }
        guard result == KERN_SUCCESS else { return 0 }
        defer { previousCPU = info }
        guard let previous = previousCPU else { return 0 }
        let user = Double(info.cpu_ticks.0 &- previous.cpu_ticks.0)
        let system = Double(info.cpu_ticks.1 &- previous.cpu_ticks.1)
        let idle = Double(info.cpu_ticks.2 &- previous.cpu_ticks.2)
        let nice = Double(info.cpu_ticks.3 &- previous.cpu_ticks.3)
        let total = user + system + idle + nice
        guard total > 0 else { return 0 }
        return min(100, max(0, (user + system + nice) / total * 100))
    }

    private func memory() -> (used: UInt64, total: UInt64) {
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64_data_t>.size / MemoryLayout<integer_t>.size)
        var stats = vm_statistics64()
        let result = withUnsafeMutablePointer(to: &stats) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { values in
                host_statistics64(host, HOST_VM_INFO64, values, &count)
            }
        }
        let total = ProcessInfo.processInfo.physicalMemory
        guard result == KERN_SUCCESS else { return (0, total) }
        let page = UInt64(getpagesize())
        let active = UInt64(stats.active_count) * page
        let wired = UInt64(stats.wire_count) * page
        let compressed = UInt64(stats.compressor_page_count) * page
        return (active + wired + compressed, total)
    }

    private func pressure() -> MemoryPressure {
        var level: Int32 = 0
        var size = MemoryLayout<Int32>.size
        guard sysctlbyname("kern.memorystatus_vm_pressure_level", &level, &size, nil, 0) == 0 else {
            return .unknown
        }
        return MemoryPressure(rawValue: Int(level)) ?? .unknown
    }

    private func batteryInfo() -> (percent: Int?, charging: Bool, watts: Double?) {
        guard let blob = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let list = IOPSCopyPowerSourcesList(blob)?.takeRetainedValue() as? [CFTypeRef],
              let first = list.first,
              let description = IOPSGetPowerSourceDescription(blob, first)?.takeUnretainedValue() as? [String: Any]
        else {
            return (nil, false, powerWatts())
        }
        let percent = description["Current Capacity"] as? Int
        let charging = (description["Is Charging"] as? Bool) ?? false
        return (percent, charging, powerWatts())
    }

    private func powerWatts() -> Double? {
        // AppleSmartBattery amperage (mA) and voltage (mV).
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSmartBattery"))
        guard service != 0 else { return nil }
        defer { IOObjectRelease(service) }
        let amperage = intProperty(service, "Amperage")
        let voltage = intProperty(service, "Voltage")
        guard let amperage, let voltage, voltage != 0 else { return nil }
        return abs(Double(amperage) * Double(voltage)) / 1_000_000
    }

    private func intProperty(_ service: io_service_t, _ key: String) -> Int? {
        guard let property = IORegistryEntryCreateCFProperty(service, key as CFString, kCFAllocatorDefault, 0)?
            .takeRetainedValue() else { return nil }
        if let number = property as? NSNumber { return number.intValue }
        return nil
    }

    private func listProcesses() -> [ProcessLoad] {
        let count = proc_listallpids(nil, 0) / Int32(MemoryLayout<pid_t>.size)
        guard count > 0 else { return [] }
        var pids = [pid_t](repeating: 0, count: Int(count))
        let filled = proc_listallpids(&pids, Int32(pids.count * MemoryLayout<pid_t>.size))
        guard filled > 0 else { return [] }
        let now = Date()
        var rows: [ProcessLoad] = []
        var nextProc: [Int32: (UInt64, Date)] = [:]
        for index in 0..<(filled / Int32(MemoryLayout<pid_t>.size)) {
            let pid = pids[Int(index)]
            guard pid > 0, pid != ownPID else { continue }
            var info = proc_bsdshortinfo()
            let infoSize = Int32(MemoryLayout<proc_bsdshortinfo>.size)
            guard proc_pidinfo(pid, PROC_PIDT_SHORTBSDINFO, 0, &info, infoSize) == infoSize else { continue }
            guard info.pbsi_uid == ownUID else { continue }
            var usage = rusage_info_v2()
            let ok = withUnsafeMutablePointer(to: &usage) { pointer in
                pointer.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { rebound in
                    proc_pid_rusage(pid, RUSAGE_INFO_V2, rebound)
                }
            } == 0
            guard ok else { continue }
            let ticks = usage.ri_user_time &+ usage.ri_system_time
            nextProc[pid] = (ticks, now)
            let cpu: Double
            if let previous = previousProc[pid] {
                let deltaTicks = ticks &- previous.0
                let nanos = Double(deltaTicks) * Double(timebase.numer) / Double(timebase.denom)
                let seconds = now.timeIntervalSince(previous.1)
                cpu = seconds > 0 ? min(800, (nanos / 1_000_000_000) / seconds * 100) : 0
            } else {
                cpu = 0
            }
            rows.append(ProcessLoad(pid: pid, name: processName(pid), bundleID: nil,
                                    cpuPercent: cpu, memoryBytes: usage.ri_phys_footprint))
        }
        previousProc = nextProc
        return rows
    }

    private func processName(_ pid: pid_t) -> String {
        var buffer = [CChar](repeating: 0, count: 256)
        let length = proc_name(pid, &buffer, UInt32(buffer.count))
        if length > 0 {
            return String(cString: buffer)
        }
        return "pid \(pid)"
    }
}
