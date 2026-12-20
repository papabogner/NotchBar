// Compile with Audio/AudioActivityMonitor.swift and Audio/SystemSounds.swift.
// The only real-system operation is a read of alert volume; all writes use preview state.
import AppKit

@main
struct SystemSoundChecks {
    @MainActor static func main() async {
        precondition(AudioHelperIdentity.isQuickLook(bundleID: "com.apple.quicklook.QuickLookUIService", processName: nil))
        precondition(AudioHelperIdentity.isQuickLook(bundleID: "com.apple.quicklook.ui.helper", processName: nil))
        precondition(AudioHelperIdentity.isQuickLook(bundleID: nil, processName: "QuickLookUIService"))
        precondition(AudioHelperIdentity.isQuickLook(bundleID: nil, processName: "QuickLookSatellite"))
        precondition(!AudioHelperIdentity.isQuickLook(bundleID: "com.apple.QuickTimePlayerX", processName: "QuickTime Player"))
        precondition(!AudioHelperIdentity.isQuickLook(bundleID: "com.example.quicklook", processName: "Reader"))
        precondition(AudioHelperIdentity.isSystemSoundServer(bundleID: "com.apple.audio.systemsoundserverd", processName: nil))
        precondition(AudioHelperIdentity.isSystemSoundServer(bundleID: nil, processName: "systemsoundserverd"))
        precondition(!AudioHelperIdentity.isSystemSoundServer(bundleID: "com.apple.audio.coreaudiod", processName: "coreaudiod"))
        precondition(!SystemSoundScript.source(level: nil).contains("set volume"))
        precondition(SystemSoundScript.source(level: -1).contains("alert volume 0\n"))
        precondition(SystemSoundScript.source(level: 101).contains("alert volume 100\n"))
        precondition(SystemSoundScript.source(level: 37).contains("alert volume 37\n"))

        let preview = SystemSounds(preview: true)
        preview.setLevel(37)
        preview.toggleMute()
        precondition(preview.level == 0)
        preview.toggleMute()
        precondition(preview.level == 37)
        preview.setLevel(200)
        precondition(preview.level == 100)
        preview.setLevel(-20)
        precondition(preview.level == 0)
        preview.refresh()
        precondition(preview.level == 0)

        let actual = await Task.detached { SystemSoundScript.perform(level: nil) }.value
        if let level = actual.level {
            print("PASS: Quick Look identities, sound-server exclusion, alert script bounds, preview isolation; real alert volume read: \(level)")
        } else {
            precondition(actual.error != nil)
            print("PASS: helper identities, alert script bounds, preview isolation; live alert read unavailable in this environment")
        }
    }
}
