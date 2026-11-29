import AppKit
import SwiftUI

enum AppearanceMode: String, CaseIterable, Identifiable, Sendable {
    case system, light, dark
    var id: String { rawValue }

    var title: String {
        switch self {
        case .system: return String(localized: "System")
        case .light: return String(localized: "Light")
        case .dark: return String(localized: "Dark")
        }
    }
}

/// Where the menu bar icon shows. Automatic means only on screens without a notch.
enum MenuBarMode: String, CaseIterable, Identifiable, Sendable {
    case automatic, always, never
    var id: String { rawValue }

    var title: String {
        switch self {
        case .automatic: return String(localized: "Without a notch")
        case .always: return String(localized: "Always")
        case .never: return String(localized: "Never")
        }
    }
}

/// Look and behaviour settings, stored in Notch DJ's defaults suite.
@MainActor
final class DJPreferences: ObservableObject {
    private enum Key {
        static let panelSize = "panelSize"
        static let template = "template"
        static let appearance = "appearance"
        static let openOnHover = "openOnHover"
        static let menuBarMode = "menuBarMode"
        static let mediaKeys = "mediaKeys"
        static let onboarding = "onboardingCompleted"
        static let activityInNotch = "activityInNotch"
        static let sourcePeeks = "sourcePeeks"
        static let animateBars = "animateLevelBars"
        static let privacyIndicators = "privacyIndicators"
        static let outputToasts = "outputToasts"
        static let volumeLimit = "volumeLimit"
        static let volumeLimitValue = "volumeLimitValue"
        static let volumeLimitHeadphonesOnly = "volumeLimitHeadphonesOnly"
        static let notchProfile = "notchProfile"
        static let notchProfileChosen = "notchProfileChosen"
        static let notchFill = "notchFill"
        static let notchCustom = "notchCustomColor"
        static let notchBorder = "notchBorder"
        static let notchShadow = "notchShadow"
        static let notchOpacity = "notchOpacity"
    }

    /// Fired when a visual setting changes so the notch can open for a live preview.
    var onCustomization: (@MainActor () -> Void)?

    @Published var panelSize: PanelSize {
        didSet { storeVisual(panelSize.rawValue, Key.panelSize) }
    }
    @Published var template: TemplateID {
        didSet { storeVisual(template.rawValue, Key.template) }
    }
    @Published var appearance: AppearanceMode {
        didSet { storeVisual(appearance.rawValue, Key.appearance) }
    }
    @Published var openOnHover: Bool {
        didSet { store(openOnHover, Key.openOnHover) }
    }
    @Published var menuBarMode: MenuBarMode {
        didSet { store(menuBarMode.rawValue, Key.menuBarMode) }
    }
    /// Transport for apps that can't be scripted sends the system media keys. Needs Accessibility.
    @Published var mediaKeys: Bool {
        didSet { store(mediaKeys, Key.mediaKeys) }
    }
    @Published var onboardingCompleted: Bool {
        didSet { store(onboardingCompleted, Key.onboarding) }
    }

    // MARK: Activity (v0.3)

    @Published var activityInNotch: Bool {
        didSet { store(activityInNotch, Key.activityInNotch) }
    }
    @Published var sourcePeeks: Bool {
        didSet { store(sourcePeeks, Key.sourcePeeks) }
    }
    @Published var animateLevelBars: Bool {
        didSet { store(animateLevelBars, Key.animateBars) }
    }
    @Published var privacyIndicators: Bool {
        didSet { store(privacyIndicators, Key.privacyIndicators) }
    }

    // MARK: Notch look

    @Published var notchProfile: NotchProfile {
        didSet { storeVisual(notchProfile.rawValue, Key.notchProfile) }
    }
    /// False until the user picks a profile (automatic default for the screen does not count).
    @Published private(set) var notchProfileChosen: Bool
    @Published var notchFill: NotchFillMode {
        didSet { storeVisual(notchFill.rawValue, Key.notchFill) }
    }
    @Published var notchCustomColor: NotchPaint {
        didSet { storeVisualPaint(notchCustomColor) }
    }
    @Published var notchBorder: Bool {
        didSet { storeVisual(notchBorder, Key.notchBorder) }
    }
    @Published var notchShadow: Bool {
        didSet { storeVisual(notchShadow, Key.notchShadow) }
    }
    @Published var notchOpacity: Double {
        didSet { storeVisual(notchOpacity, Key.notchOpacity) }
    }

    // MARK: Extras

    @Published var outputToasts: Bool {
        didSet { store(outputToasts, Key.outputToasts) }
    }
    @Published var volumeLimitEnabled: Bool {
        didSet { store(volumeLimitEnabled, Key.volumeLimit) }
    }
    @Published var volumeLimitValue: Double {
        didSet { store(volumeLimitValue, Key.volumeLimitValue) }
    }
    @Published var volumeLimitHeadphonesOnly: Bool {
        didSet { store(volumeLimitHeadphonesOnly, Key.volumeLimitHeadphonesOnly) }
    }

    @Published private(set) var systemIsDark: Bool

    private let isPreview: Bool
    private var appearanceObservation: NSKeyValueObservation?

    init(preview: TemplateID? = nil, dark: Bool = true) {
        let suite = DJDefaults.suite
        if let preview {
            isPreview = true
            panelSize = .regular
            template = preview
            appearance = dark ? .dark : .light
            openOnHover = true
            menuBarMode = .automatic
            mediaKeys = false
            onboardingCompleted = true
            activityInNotch = true
            sourcePeeks = true
            animateLevelBars = true
            privacyIndicators = true
            notchProfile = .island
            notchProfileChosen = true
            notchFill = .black
            notchCustomColor = .sample
            notchBorder = false
            notchShadow = true
            notchOpacity = 1
            outputToasts = true
            volumeLimitEnabled = false
            volumeLimitValue = 0.7
            volumeLimitHeadphonesOnly = true
            systemIsDark = dark
            return
        }
        isPreview = false
        panelSize = PanelSize(rawValue: suite.string(forKey: Key.panelSize) ?? "") ?? .regular
        template = TemplateID(rawValue: suite.string(forKey: Key.template) ?? "") ?? .studio
        appearance = AppearanceMode(rawValue: suite.string(forKey: Key.appearance) ?? "") ?? .system
        openOnHover = suite.object(forKey: Key.openOnHover) as? Bool ?? true
        menuBarMode = MenuBarMode(rawValue: suite.string(forKey: Key.menuBarMode) ?? "") ?? .automatic
        mediaKeys = suite.object(forKey: Key.mediaKeys) as? Bool ?? false
        onboardingCompleted = suite.bool(forKey: Key.onboarding)
        activityInNotch = suite.object(forKey: Key.activityInNotch) as? Bool ?? true
        sourcePeeks = suite.object(forKey: Key.sourcePeeks) as? Bool ?? true
        animateLevelBars = suite.object(forKey: Key.animateBars) as? Bool ?? true
        privacyIndicators = suite.object(forKey: Key.privacyIndicators) as? Bool ?? true
        notchProfileChosen = suite.bool(forKey: Key.notchProfileChosen)
        notchProfile = NotchProfile(rawValue: suite.string(forKey: Key.notchProfile) ?? "") ?? .classic
        notchFill = NotchFillMode(rawValue: suite.string(forKey: Key.notchFill) ?? "") ?? .black
        if let data = suite.data(forKey: Key.notchCustom),
           let paint = try? JSONDecoder().decode(NotchPaint.self, from: data) {
            notchCustomColor = paint
        } else {
            notchCustomColor = NotchPaint(r: 0.18, g: 0.22, b: 0.48, a: 1)
        }
        notchBorder = suite.object(forKey: Key.notchBorder) as? Bool ?? false
        notchShadow = suite.object(forKey: Key.notchShadow) as? Bool ?? true
        notchOpacity = suite.object(forKey: Key.notchOpacity) as? Double ?? 1
        outputToasts = suite.object(forKey: Key.outputToasts) as? Bool ?? true
        volumeLimitEnabled = suite.object(forKey: Key.volumeLimit) as? Bool ?? false
        volumeLimitValue = suite.object(forKey: Key.volumeLimitValue) as? Double ?? 0.7
        volumeLimitHeadphonesOnly = suite.object(forKey: Key.volumeLimitHeadphonesOnly) as? Bool ?? true
        systemIsDark = Self.readSystemDark()
        let prefs = self
        appearanceObservation = NSApp.observe(\.effectiveAppearance, options: [.new]) { _, _ in
            MainActor.assumeIsolated { prefs.systemAppearanceChanged() }
        }
    }

    /// Island on screens without a hardware notch, Classic otherwise — only before the user picks.
    func applyDefaultProfile(hasNotch: Bool) {
        guard !isPreview, !notchProfileChosen else { return }
        let next: NotchProfile = hasNotch ? .classic : .island
        guard notchProfile != next else { return }
        let callback = onCustomization
        onCustomization = nil
        notchProfile = next
        onCustomization = callback
        DJDefaults.suite.set(next.rawValue, forKey: Key.notchProfile)
    }

    func markNotchProfileChosen() {
        guard !isPreview, !notchProfileChosen else { return }
        notchProfileChosen = true
        DJDefaults.suite.set(true, forKey: Key.notchProfileChosen)
    }

    /// Light or dark after the template's limits and the appearance setting.
    var isDark: Bool {
        let current = template.template
        if !current.supportsLight { return true }
        if !current.supportsDark { return false }
        switch appearance {
        case .system: return systemIsDark
        case .light: return false
        case .dark: return true
        }
    }

    var tokens: ThemeTokens { template.template.tokens(dark: isDark) }

    func tokens(for id: TemplateID) -> ThemeTokens {
        let candidate = id.template
        let dark: Bool
        if !candidate.supportsLight {
            dark = true
        } else if !candidate.supportsDark {
            dark = false
        } else {
            switch appearance {
            case .system: dark = systemIsDark
            case .light: dark = false
            case .dark: dark = true
            }
        }
        return candidate.tokens(dark: dark)
    }

    private func systemAppearanceChanged() {
        let dark = Self.readSystemDark()
        if dark != systemIsDark { systemIsDark = dark }
    }

    private static func readSystemDark() -> Bool {
        NSApp.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
    }

    private func store(_ value: Any, _ key: String) {
        guard !isPreview else { return }
        DJDefaults.suite.set(value, forKey: key)
    }

    private func storeVisual(_ value: Any, _ key: String) {
        store(value, key)
        notifyCustomization()
    }

    private func storeVisualPaint(_ paint: NotchPaint) {
        guard !isPreview else { return }
        if let data = try? JSONEncoder().encode(paint) {
            DJDefaults.suite.set(data, forKey: Key.notchCustom)
        }
        notifyCustomization()
    }

    private func notifyCustomization() {
        guard !isPreview else { return }
        onCustomization?()
    }
}
