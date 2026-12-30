// @copyright André Trettin

#if !os(tvOS)

import CoreRPG
import GameRPG
import AppIntents

/// The app-wide "search in MasterRPG" entry point for OS 26, where the system search schema is `.system.search`. Only one
/// type of the app may claim it, so it fills the cross-module search, as `SearchInAppIntent` does for OS 27. The
/// per-module `Search…Intent`s are plain actions for Shortcuts. See CODE_AUDIT_32 §4.1.
@AppIntent(schema: .system.search)
public struct SystemSearchIntent: ShowInAppSearchResultsIntent {
    public static let title: LocalizedStringResource = "Search MasterRPG"
    public static let searchScopes: [StringSearchScope] = [.general]

    public var criteria: StringSearchCriteria

    @Dependency var appModel: AppModel

    public init() {}

    @MainActor
    public func perform() async throws -> some IntentResult {
        try await appModel.showSearch(for: criteria.term)
        return .result()
    }
}

#if os(iOS)
extension SystemSearchIntent: TargetContentProvidingIntent {}
#endif

extension AppModel {
    /// Shows what the cross-module search finds for `term`, once the library is loaded.
    @MainActor
    func showSearch(for term: String) async throws {
        // The search runs on a loaded library, as the other intents wait for it. See CODE_AUDIT_30 §5.45.
        try await requireReadyDatabase()
        gameRoot.showSearchResults(for: term)
        routeToModule(.search)
    }
}

#endif
