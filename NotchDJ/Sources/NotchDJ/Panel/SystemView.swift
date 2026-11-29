// Based on NotchBar (https://github.com/srisanthosh/NotchBar), GPLv3.
// Original copyright remains with the NotchBar authors. Notch DJ changes are under the same license.
import SwiftUI

/// SYSTEM tab: CPU, memory, thermal, battery and top processes.
struct SystemView: View {
    @EnvironmentObject private var system: SystemMonitor
    @EnvironmentObject private var prefs: DJPreferences
    @Environment(\.djTokens) private var tokens
    @Environment(\.panelMetrics) private var metrics
    @State private var confirmPID: Int32?
    @State private var forceConfirm = false

    var body: some View {
        let snap = system.snapshot
        HStack(alignment: .top, spacing: metrics.padding) {
            VStack(alignment: .leading, spacing: 12) {
                SectionLabel(String(localized: "SYSTEM"))
                gaugeRow(snap)
                if let battery = snap.batteryPercent {
                    HStack(spacing: 8) {
                        Image(systemName: snap.isCharging ? "battery.100.bolt" : "battery.100")
                        Text(verbatim: "\(battery)%")
                            .djFont(.value)
                            .monospacedDigit()
                        if let watts = snap.watts {
                            Text(verbatim: String(format: "%.1f W", watts))
                                .djFont(.caption)
                                .foregroundStyle(tokens.tertiary)
                        }
                        Spacer(minLength: 0)
                        Text(thermalTitle(snap.thermal))
                            .djFont(.caption)
                            .foregroundStyle(tokens.secondary)
                    }
                }
                Sparkline(values: snap.cpuHistory, tint: tokens.accent)
                    .frame(height: 36)
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .djCard(padding: 12)

            processColumn(title: String(localized: "CPU"), rows: snap.topCPU, cpu: true)
            processColumn(title: String(localized: "Memory"), rows: snap.topMemory, cpu: false)
        }
    }

    private func gaugeRow(_ snap: SystemSnapshot) -> some View {
        HStack(spacing: 16) {
            metric(String(localized: "CPU"),
                   String(format: "%.0f%%", snap.cpuPercent),
                   detail: nil)
            metric(String(localized: "Memory"),
                   memoryLabel(snap),
                   detail: snap.pressure.title)
        }
    }

    private func metric(_ title: String, _ value: String, detail: String?) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).djFont(.label).foregroundStyle(tokens.tertiary)
            Text(verbatim: value).djFont(.bigValue).monospacedDigit()
            if let detail {
                Text(detail).djFont(.caption).foregroundStyle(tokens.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func processColumn(title: String, rows: [ProcessLoad], cpu: Bool) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionLabel(title)
            if rows.isEmpty {
                Text("Samples appear while this tab is open.")
                    .djFont(.caption)
                    .foregroundStyle(tokens.tertiary)
            } else {
                ForEach(rows) { row in
                    processRow(row, cpu: cpu)
                }
            }
            Spacer(minLength: 0)
        }
        .frame(width: metrics.size == .compact ? 180 : 200)
        .frame(maxHeight: .infinity, alignment: .topLeading)
        .djCard(padding: 12)
    }

    private func processRow(_ row: ProcessLoad, cpu: Bool) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                AppIconView(bundleID: row.bundleID, size: 18)
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: row.name)
                        .djFont(.caption)
                        .lineLimit(1)
                    Text(verbatim: cpu
                           ? String(format: "%.0f%%", row.cpuPercent)
                           : byteLabel(row.memoryBytes))
                        .djFont(.label)
                        .foregroundStyle(tokens.tertiary)
                        .monospacedDigit()
                }
                Spacer(minLength: 0)
                if confirmPID == row.pid {
                    HStack(spacing: 4) {
                        Button(forceConfirm ? String(localized: "Force Quit") : String(localized: "Quit")) {
                            system.quit(pid: row.pid, force: forceConfirm)
                            confirmPID = nil
                        }
                        .buttonStyle(.plain)
                        .djFont(.label)
                        .foregroundStyle(tokens.meterHot)
                        Button(String(localized: "Cancel")) { confirmPID = nil }
                            .buttonStyle(.plain)
                            .djFont(.label)
                            .foregroundStyle(tokens.tertiary)
                    }
                } else {
                    Menu {
                        Button(String(localized: "Quit")) {
                            confirmPID = row.pid
                            forceConfirm = false
                        }
                        Button(String(localized: "Force Quit")) {
                            confirmPID = row.pid
                            forceConfirm = true
                        }
                    } label: {
                        Image(systemName: "ellipsis")
                            .font(.system(size: 11, weight: .semibold))
                            .frame(width: 22, height: 22)
                            .contentShape(Rectangle())
                    }
                    .menuStyle(.button)
                    .buttonStyle(.plain)
                    .menuIndicator(.hidden)
                }
            }
        }
    }

    private func memoryLabel(_ snap: SystemSnapshot) -> String {
        guard snap.memoryTotalBytes > 0 else { return "–" }
        let used = Double(snap.memoryUsedBytes) / Double(snap.memoryTotalBytes) * 100
        return String(format: "%.0f%%", used)
    }

    private func byteLabel(_ bytes: UInt64) -> String {
        let gb = Double(bytes) / 1_073_741_824
        if gb >= 1 { return String(format: "%.1f GB", gb) }
        let mb = Double(bytes) / 1_048_576
        return String(format: "%.0f MB", mb)
    }

    private func thermalTitle(_ state: ProcessInfo.ThermalState) -> String {
        switch state {
        case .nominal: return String(localized: "Cool")
        case .fair: return String(localized: "Fair")
        case .serious: return String(localized: "Warm")
        case .critical: return String(localized: "Hot")
        @unknown default: return String(localized: "Unknown")
        }
    }
}

private struct Sparkline: View {
    let values: [Double]
    var tint: Color

    var body: some View {
        GeometryReader { geo in
            let maxValue = max(values.max() ?? 1, 1)
            Path { path in
                guard values.count > 1 else { return }
                for (index, value) in values.enumerated() {
                    let x = geo.size.width * CGFloat(index) / CGFloat(values.count - 1)
                    let y = geo.size.height * (1 - CGFloat(value / maxValue))
                    if index == 0 { path.move(to: CGPoint(x: x, y: y)) }
                    else { path.addLine(to: CGPoint(x: x, y: y)) }
                }
            }
            .stroke(tint, style: StrokeStyle(lineWidth: 1.5, lineJoin: .round))
        }
        .accessibilityHidden(true)
    }
}
