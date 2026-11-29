// Based on NotchBar (https://github.com/srisanthosh/NotchBar), GPLv3.
// Original copyright remains with the NotchBar authors. Notch DJ changes are under the same license.
import Foundation

/// A short expansion of the closed notch: a new source, an output change, a notice, or an alert.
struct NotchPeek: Equatable, Identifiable, Sendable {
    enum Kind: String, Sendable {
        case source, output, notice, alert
    }

    enum Action: String, Sendable {
        case quit, ignore, switchBack, openSystem
    }

    var id = UUID()
    var kind: Kind
    var title: String
    var subtitle: String = ""
    var symbol: String?
    var bundleID: String?
    var actions: [Action] = []
    /// Used by output peeks to offer "Switch back".
    var previousOutputUID: String?

    var priority: Int {
        switch kind {
        case .alert: return 3
        case .source: return 2
        case .output: return 1
        case .notice: return 0
        }
    }

    var autoDismiss: TimeInterval {
        switch kind {
        case .source: return 2.5
        case .output, .notice: return 3.5
        case .alert: return 10
        }
    }

    var hasActions: Bool { !actions.isEmpty }

    func title(for action: Action) -> String {
        switch action {
        case .quit: return String(localized: "Quit")
        case .ignore: return String(localized: "Ignore")
        case .switchBack: return String(localized: "Switch back")
        case .openSystem: return String(localized: "Show")
        }
    }
}
