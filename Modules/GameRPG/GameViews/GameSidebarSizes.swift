// @copyright André Trettin

import CoreGraphics
import Foundation

/// A view the game screen shows in its sidebar. Each has its own width.
enum GameSidebarPanel: String, CaseIterable, Sendable {
    /// The Game View (Adventure, Character, ...).
    case game
    /// The Other View: the module list.
    case modules
    /// The Battle Round.
    case battle
}

/// What a set of sizes belongs to. Every layout keeps its own: a width that suits the single
/// column is not one for two columns side by side.
enum GameSidebarSizeScope: String, CaseIterable, Sendable {
    case single
    case horizontal
    case vertical
    /// The panel below the game screen (the iPhone, and the iPad's bottom placement).
    case bottom
    /// The bottom panel's two columns side by side. Only holds the share of the width the leading
    /// column takes; the panel's height belongs to `.bottom`.
    case bottomColumns

    init(layout: GameSidebarLayout, placement: GameSidebarPlacement) {
        if placement == .bottom {
            self = .bottom
            return
        }
        switch layout {
        case .single: self = .single
        case .horizontal: self = .horizontal
        case .vertical: self = .vertical
        }
    }
}

/// The sizes the person dragged the sidebar panels to: a width per panel and layout, and one
/// share per layout that splits a height (the top panel's of the horizontal layout, the bottom
/// panel's of the screen). A missing value is the preset. Pure, so the rules can be tested and the
/// values stored as one string in the settings.
struct GameSidebarSizes: Equatable, Sendable {
    /// The narrowest a panel can be dragged to.
    static let minimumPanelWidth: CGFloat = 240

    /// The share of its height the top panel of the horizontal layout can take.
    static let splitFractionRange: ClosedRange<CGFloat> = 0.2 ... 0.8

    /// The share of the screen height the bottom panel can take.
    static let bottomFractionRange: ClosedRange<CGFloat> = 0.25 ... 0.9

    /// The share of the bottom panel's width the leading column can take.
    static let columnsFractionRange: ClosedRange<CGFloat> = 0.25 ... 0.75

    private var values: [String: Double] = [:]

    init() {}

    /// Reads the string `json` gives back; anything unreadable or not finite is dropped.
    init(json: String) {
        guard let data = json.data(using: .utf8),
              let decoded = try? JSONDecoder().decode([String: Double].self, from: data) else { return }
        values = decoded.filter { $0.value.isFinite && $0.value > 0 }
    }

    var json: String {
        // Sorted, so the same sizes always give the same string and saving never loops.
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        guard !values.isEmpty,
              let data = try? encoder.encode(values),
              let text = String(data: data, encoding: .utf8) else { return "" }
        return text
    }

    var isEmpty: Bool {
        values.isEmpty
    }

    func width(of panel: GameSidebarPanel, in scope: GameSidebarSizeScope) -> CGFloat? {
        values[Self.widthKey(panel, scope)].map { CGFloat($0) }
    }

    mutating func setWidth(_ width: CGFloat, of panel: GameSidebarPanel, in scope: GameSidebarSizeScope) {
        guard width.isFinite, width > 0 else { return }
        values[Self.widthKey(panel, scope)] = Double(width)
    }

    mutating func resetWidth(of panel: GameSidebarPanel, in scope: GameSidebarSizeScope) {
        values[Self.widthKey(panel, scope)] = nil
    }

    func fraction(in scope: GameSidebarSizeScope) -> CGFloat? {
        values[Self.fractionKey(scope)].map { CGFloat($0) }
    }

    mutating func setFraction(_ fraction: CGFloat, in scope: GameSidebarSizeScope) {
        guard fraction.isFinite, fraction > 0 else { return }
        values[Self.fractionKey(scope)] = Double(fraction)
    }

    mutating func resetFraction(in scope: GameSidebarSizeScope) {
        values[Self.fractionKey(scope)] = nil
    }

    /// Back to the presets for one layout; the other layouts keep their sizes.
    mutating func reset(_ scope: GameSidebarSizeScope) {
        for panel in GameSidebarPanel.allCases {
            resetWidth(of: panel, in: scope)
        }
        resetFraction(in: scope)
    }

    private static func widthKey(_ panel: GameSidebarPanel, _ scope: GameSidebarSizeScope) -> String {
        "\(scope.rawValue).\(panel.rawValue)"
    }

    private static func fractionKey(_ scope: GameSidebarSizeScope) -> String {
        "\(scope.rawValue).fraction"
    }
}
