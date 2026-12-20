import AppKit
import Combine

/// The menu bar icon. By default it shows only when the screen has no notch, and then the pill
/// at the top of the screen is hidden: the icon opens the panel instead.
@MainActor
final class StatusItemController: NSObject {
    private let model: DJModel
    private var item: NSStatusItem?
    private var observers: Set<AnyCancellable> = []

    init(model: DJModel) {
        self.model = model
        super.init()
        let controller = self
        model.prefs.$menuBarMode
            .removeDuplicates()
            .sink { _ in DispatchQueue.main.async { MainActor.assumeIsolated { controller.update() } } }
            .store(in: &observers)
        model.$geometry
            .map(\.hasNotch)
            .removeDuplicates()
            .sink { _ in DispatchQueue.main.async { MainActor.assumeIsolated { controller.update() } } }
            .store(in: &observers)
        update()
    }

    private func update() {
        let hasNotch = model.geometry.hasNotch
        let show: Bool
        switch model.prefs.menuBarMode {
        case .automatic: show = !hasNotch
        case .always: show = true
        case .never: show = false
        }
        if show { install() } else { remove() }
        let hidesPill = show && !hasNotch
        if model.hidesPill != hidesPill { model.hidesPill = hidesPill }
    }

    private func install() {
        guard item == nil else { return }
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let button = item.button {
            let image = NSImage(systemSymbolName: "slider.vertical.3", accessibilityDescription: "Notch DJ")
            image?.isTemplate = true
            button.image = image
            button.target = self
            button.action = #selector(clicked(_:))
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
            button.toolTip = "Notch DJ"
        }
        self.item = item
    }

    private func remove() {
        guard let item else { return }
        NSStatusBar.system.removeStatusItem(item)
        self.item = nil
    }

    @objc private func clicked(_ sender: NSStatusBarButton) {
        let event = NSApp.currentEvent
        if event?.type == .rightMouseUp || event?.modifierFlags.contains(.control) == true {
            showMenu(from: sender)
        } else {
            model.toggle()
        }
    }

    private func showMenu(from button: NSStatusBarButton) {
        let menu = NSMenu()
        add(menu, String(localized: "Open Notch DJ"), #selector(openPanel))
        menu.addItem(.separator())

        let output = NSMenuItem(title: String(localized: "Output"), action: nil, keyEquivalent: "")
        let outputMenu = NSMenu()
        model.mixer.refreshOutputChoices()
        let current = model.mixer.currentOutputUID()
        for device in model.mixer.outputDevices() {
            let item = NSMenuItem(title: device.name, action: #selector(selectOutput(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = device.uid
            item.state = device.uid == current ? .on : .off
            outputMenu.addItem(item)
        }
        output.submenu = outputMenu
        menu.addItem(output)

        let sleep = NSMenuItem(title: String(localized: "Sleep timer"), action: nil, keyEquivalent: "")
        let sleepMenu = NSMenu()
        for (title, minutes) in [
            (String(localized: "15 minutes"), 15),
            (String(localized: "30 minutes"), 30),
            (String(localized: "45 minutes"), 45),
            (String(localized: "60 minutes"), 60),
        ] {
            let item = NSMenuItem(title: title, action: #selector(sleepMinutes(_:)), keyEquivalent: "")
            item.target = self
            item.tag = minutes
            sleepMenu.addItem(item)
        }
        let end = NSMenuItem(title: String(localized: "End of track"), action: #selector(sleepEndOfTrack), keyEquivalent: "")
        end.target = self
        sleepMenu.addItem(end)
        if model.sleepRemaining != nil {
            sleepMenu.addItem(.separator())
            let cancel = NSMenuItem(title: String(localized: "Cancel timer"), action: #selector(cancelSleep), keyEquivalent: "")
            cancel.target = self
            sleepMenu.addItem(cancel)
        }
        sleep.submenu = sleepMenu
        menu.addItem(sleep)

        menu.addItem(.separator())
        add(menu, String(localized: "Settings…"), #selector(openSettings))
        add(menu, String(localized: "Show Onboarding…"), #selector(openOnboarding))
        menu.addItem(.separator())
        let quit = NSMenuItem(title: String(localized: "Quit Notch DJ"), action: #selector(NSApplication.terminate(_:)),
                              keyEquivalent: "")
        menu.addItem(quit)
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: button.bounds.height + 4), in: button)
    }

    private func add(_ menu: NSMenu, _ title: String, _ action: Selector) {
        let entry = NSMenuItem(title: title, action: action, keyEquivalent: "")
        entry.target = self
        menu.addItem(entry)
    }

    @objc private func openPanel() { model.open() }
    @objc private func openSettings() { model.showSettings() }
    @objc private func openOnboarding() { model.showOnboarding() }
    @objc private func selectOutput(_ sender: NSMenuItem) {
        guard let uid = sender.representedObject as? String else { return }
        model.mixer.setSystemOutput(uid: uid)
    }
    @objc private func sleepMinutes(_ sender: NSMenuItem) { model.startSleepTimer(minutes: sender.tag) }
    @objc private func sleepEndOfTrack() { model.startSleepTimerEndOfTrack() }
    @objc private func cancelSleep() { model.cancelSleepTimer() }
}
