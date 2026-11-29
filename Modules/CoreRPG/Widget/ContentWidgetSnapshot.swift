// @copyright André Trettin

#if !os(tvOS)
import Foundation
import WidgetKit

public enum ContentWidgetKind {
    public static let characters = "CharacterContentWidget"
    public static let adventures = "AdventureContentWidget"
}

public struct ContentWidgetItem: Codable, Equatable, Identifiable, Sendable {
    public init(id: UUID, name: String) {
        self.id = id
        self.name = name
    }

    public let id: UUID
    public let name: String
}

public struct ContentWidgetSnapshot: Codable, Equatable, Sendable {
    public init(module: NetworkModules, totalCount: Int, items: [ContentWidgetItem]) {
        self.module = module
        self.totalCount = totalCount
        self.items = items
    }

    public let module: NetworkModules
    public let totalCount: Int
    public let items: [ContentWidgetItem]

    public static func load(for module: NetworkModules) -> Self {
        guard let data = UserDefaults.appGroupDefaults?
            .data(forKey: storageKey(for: module)),
              let snapshot = try? JSONCoding.decoder.decode(Self.self, from: data) else {
            return Self(module: module, totalCount: 0, items: [])
        }
        return snapshot
    }

    /// Writes the snapshot the content widgets show, into the app group.
    ///
    /// Only items that are fully visible and not a special category are published, at most four,
    /// and only their names and ids. That is a deliberate product decision: the widgets exist to
    /// show and open the person's own characters and adventures from the Home Screen, so the
    /// names are readable there like any other widget's text. The widget marks them
    /// `privacySensitive()`, so the system hides them where it redacts private content. Anyone
    /// who does not want names on the Home Screen does not add the widget. See CODE_AUDIT_26 §6.17.
    @MainActor
    public static func publish(module: NetworkModules, from dataModel: ItemDataModel) {
        publish(module: module, from: dataModel, defaults: UserDefaults.appGroupDefaults) { kind in
            WidgetCenter.shared.reloadTimelines(ofKind: kind)
        }
    }

    /// `publish(module:from:)` with the store and the timeline reload passed in, for tests.
    @MainActor
    static func publish(
        module: NetworkModules,
        from dataModel: ItemDataModel,
        defaults: UserDefaults?,
        reloadTimelines: (String) -> Void
    ) {
        let visibleItems = dataModel.items.compactMap { itemId -> ContentWidgetItem? in
            guard let item = dataModel.itemData[itemId] as? any ItemDataAccessible,
                  item.displayState == DisplayStateMask.fullVisible.rawValue,
                  !item.specialCategory,
                  !item.name.isEmpty else { return nil }
            return ContentWidgetItem(id: item.id, name: item.name)
        }
        let snapshot = Self(
            module: module,
            totalCount: visibleItems.count,
            items: Array(visibleItems.prefix(4))
        )
        // Every save publishes: an unchanged snapshot is neither written nor reloaded, which
        // spent the widgets' reload budget for nothing. Compared as values: the plain encoder's
        // bytes are not stable across encodings. See CODE_AUDIT_30 §7.7.
        let key = storageKey(for: module)
        if let stored = defaults?.data(forKey: key),
           (try? JSONCoding.decoder.decode(Self.self, from: stored)) == snapshot {
            return
        }
        guard let data = try? JSONCoding.encoder.encode(snapshot) else { return }
        defaults?.set(data, forKey: key)
        reloadTimelines(widgetKind(for: module))
    }

    public var rootURL: URL? {
        URL(string: "\(URL.appScheme)://\(module.token)")
    }

    public func itemURL(for item: ContentWidgetItem) -> URL? {
        URL(string: "\(URL.appScheme)://\(module.token)/1/\(item.id)")
    }

    private static func storageKey(for module: NetworkModules) -> String {
        switch module {
        case .value: "characterWidgetSnapshot"
        case .adventure: "adventureWidgetSnapshot"
        default: "contentWidgetSnapshot.\(module.token)"
        }
    }

    private static func widgetKind(for module: NetworkModules) -> String {
        switch module {
        case .value: ContentWidgetKind.characters
        case .adventure: ContentWidgetKind.adventures
        default: "ContentWidget.\(module.token)"
        }
    }
}
#endif
