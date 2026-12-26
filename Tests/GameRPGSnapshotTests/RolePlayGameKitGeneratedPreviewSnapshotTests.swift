// @copyright André Trettin

import Foundation
import SnapshotTesting
import SwiftData
import SwiftUI
import Testing
import AdventureRPG
import AudioRPG
import CharacterRPG
import CoreRPG
import DiceRPG
import GameRPG
import GeneratorRPG
import MapRPG
import PdfRPG
import PhotoRPG
import SpaceRPG
import StoreKit
import TableRPG
import WeatherRPG
@testable import RolePlayGameKit

@MainActor
@Suite(.serialized, .snapshots, .tags(.snapshot))
struct RolePlayGameKitGeneratedPreviewSnapshotTests {
    // snapshot-root: RolePlayGameKit::InAppView
    @Test("InAppView")
    func snapshotInAppView() async throws {
        try await assertPreviewSnapshot("InAppView") { appModel in
            RolePlayGameKit.InAppView(inAppController: InAppController(model: InAppModel()))
        }
    }

    // snapshot-root: RolePlayGameKit::AppGameTypeDestinationView
    @Test("AppGameTypeDestinationView")
    func snapshotAppGameTypeDestinationView() async throws {
        try await assertPreviewSnapshot("AppGameTypeDestinationView") { appModel in
            RolePlayGameKit.AppGameTypeDestinationView(type: .gameSetup)
                .environment(appModel)
        }
    }

    // snapshot-root: RolePlayGameKit::AppInitialRouteTypeDestinationView
    @Test("AppInitialRouteTypeDestinationView")
    func snapshotAppInitialRouteTypeDestinationView() async throws {
        try await assertPreviewSnapshot("AppInitialRouteTypeDestinationView") { appModel in
            RolePlayGameKit.AppInitialRouteTypeDestinationView(route: .initializing)
                .environment(appModel)
        }
    }

    // snapshot-root: RolePlayGameKit::ExtendedTabRouteDestinationView
    @Test("ExtendedTabRouteDestinationView")
    func snapshotExtendedTabRouteDestinationView() async throws {
        try await assertPreviewSnapshot("ExtendedTabRouteDestinationView") { appModel in
            RolePlayGameKit.ExtendedTabRouteDestinationView(route: .settings)
                .environment(appModel)
        }
    }

    // snapshot-root: RolePlayGameKit::GameSetupDestinationView
    @Test("GameSetupDestinationView")
    func snapshotGameSetupDestinationView() async throws {
        try await assertPreviewSnapshot("GameSetupDestinationView") { appModel in
            RolePlayGameKit.GameSetupDestinationView()
                .environment(appModel)
                .environment(AppWindowSizeModel())
                .environment(appModel.scenesManager)
        }
    }

    // snapshot-root: RolePlayGameKit::GameStatisticsRouteDestinationView
    @Test("GameStatisticsRouteDestinationView")
    func snapshotGameStatisticsRouteDestinationView() async throws {
        try await assertPreviewSnapshot("GameStatisticsRouteDestinationView") { appModel in
            RolePlayGameKit.GameStatisticsRouteDestinationView()
                .environment(appModel)
        }
    }

    // snapshot-root: RolePlayGameKit::RouteDestinationView
    @Test("RouteDestinationView")
    func snapshotRouteDestinationView() async throws {
        try await assertPreviewSnapshot("RouteDestinationView") { appModel in
            RolePlayGameKit.RouteDestinationView(route: .settings)
                .environment(appModel)
        }
    }

    // snapshot-root: RolePlayGameKit::SettingsRouteDestinationView
    @Test("SettingsRouteDestinationView")
    func snapshotSettingsRouteDestinationView() async throws {
        try await assertPreviewSnapshot("SettingsRouteDestinationView") { appModel in
            RolePlayGameKit.SettingsRouteDestinationView(route: .validate)
                .environment(appModel)
        }
    }

    // snapshot-root: RolePlayGameKit::AppImportView
    @Test("AppImportView")
    func snapshotAppImportView() async throws {
        try await assertPreviewSnapshot("AppImportView") { appModel in
            RolePlayGameKit.AppImportView(appModel: appModel)
        }
    }

    // snapshot-root: RolePlayGameKit::AppInspectorView
    @Test("AppInspectorView")
    func snapshotAppInspectorView() async throws {
        try await assertPreviewSnapshot("AppInspectorView") { appModel in
            RolePlayGameKit.AppInspectorView(module: .adventure)
                .environment(appModel)
        }
    }

    // snapshot-root: RolePlayGameKit::ColorSchemeView
    @Test("ColorSchemeView")
    func snapshotColorSchemeView() async throws {
        try await assertPreviewSnapshot("ColorSchemeView") { appModel in
            RolePlayGameKit.ColorSchemeView(colorScheme: .system)
                .padding()
        }
    }

    // snapshot-root: RolePlayGameKit::DataBaseAppStoreAvailable
    @Test("DataBaseAppStoreAvailable")
    func snapshotDataBaseAppStoreAvailable() async throws {
        try await assertPreviewSnapshot("DataBaseAppStoreAvailable") { appModel in
            RolePlayGameKit.DataBaseAppStoreAvailable<Text>(appModel: {
                appModel.appNavigationModel.initialRouteType = .ready
                return appModel
            }()) { _ in
                Text(verbatim: "Editor Ready")
            }
        }
    }

    // snapshot-root: RolePlayGameKit::DatabaseInitializationView
    @Test("DatabaseInitializationView")
    func snapshotDatabaseInitializationView() async throws {
        try await assertPreviewSnapshot("DatabaseInitializationView") { appModel in
            RolePlayGameKit.DatabaseInitializationView(performsInitialization: false)
                .environment(appModel)
        }
    }

    // snapshot-root: RolePlayGameKit::DestinationReadyView
    @Test("DestinationReadyView")
    func snapshotDestinationReadyView() async throws {
        try await assertPreviewSnapshot("DestinationReadyView") { appModel in
            RolePlayGameKit.DestinationReadyView()
                .environment(appModel)
        }
    }

    // snapshot-root: RolePlayGameKit::ExtendedTabBar
    @Test("ExtendedTabBar")
    func snapshotExtendedTabBar() async throws {
        try await assertPreviewSnapshot("ExtendedTabBar") { appModel in
            RolePlayGameKit.ExtendedTabBar(restoresState: false)
                .environment(appModel)
        }
    }

    // snapshot-root: RolePlayGameKit::ModuleTabLabel
    @Test("ModuleTabLabel")
    func snapshotModuleTabLabel() async throws {
        try await assertPreviewSnapshot("ModuleTabLabel") { appModel in
            RolePlayGameKit.ModuleTabLabel(route: .game)
                .padding()
        }
    }

    // snapshot-root: RolePlayGameKit::SettingsView
    @Test("SettingsView")
    func snapshotSettingsView() async throws {
        try await assertPreviewSnapshot("SettingsView") { appModel in
            RolePlayGameKit.SettingsView(store: appModel)
        }
    }

    // snapshot-root: RolePlayGameKit::SplitDetailView
    @Test("SplitDetailView")
    func snapshotSplitDetailView() async throws {
        try await assertPreviewSnapshot("SplitDetailView") { appModel in
            RolePlayGameKit.SplitDetailView(module: .adventure)
                .environment(appModel)
        }
    }

    // snapshot-root: RolePlayGameKit::SplitEditorNavigation
    @Test("SplitEditorNavigation")
    func snapshotSplitEditorNavigation() async throws {
        try await assertPreviewSnapshot("SplitEditorNavigation") { appModel in
            RolePlayGameKit.SplitEditorNavigation()
                .environment(appModel)
                .environment(appModel.scenesManager)
        }
    }

    // snapshot-root: RolePlayGameKit::SplitNavigation
    @Test("SplitNavigation")
    func snapshotSplitNavigation() async throws {
        try await assertPreviewSnapshot("SplitNavigation") { appModel in
            RolePlayGameKit.SplitNavigation(restoresState: false)
                .environment(appModel)
                .environment(appModel.appNavigationModel)
                .environment(AppWindowSizeModel())
        }
    }

    // snapshot-root: RolePlayGameKit::SplitVisionNavigation
    @Test("SplitVisionNavigation")
    func snapshotSplitVisionNavigation() async throws {
        try await assertPreviewSnapshot("SplitVisionNavigation") { appModel in
            RolePlayGameKit.SplitVisionNavigation(restoresState: false)
                .environment(appModel)
                .environment(appModel.scenesManager)
        }
    }

    // snapshot-root: RolePlayGameKit::SplitWithDetailView
    @Test("SplitWithDetailView")
    func snapshotSplitWithDetailView() async throws {
        try await assertPreviewSnapshot("SplitWithDetailView") { appModel in
            RolePlayGameKit.SplitWithDetailView(
                tab: .adventures,
                column: .constant(.all),
                preferredCompactColumn: .constant(.content),
                appModel: appModel
            )
            .environment(appModel)
            .environment(appModel.appNavigationModel)
            .environment(AppWindowSizeModel())
        }
    }

    // snapshot-root: RolePlayGameKit::TabRootView
    @Test("TabRootView")
    func snapshotTabRootView() async throws {
        try await assertPreviewSnapshot("TabRootView") { appModel in
            RolePlayGameKit.TabRootView(appModel: appModel)
                .environment(AppWindowSizeModel())
        }
    }

    // snapshot-root: RolePlayGameKit::TabSidebar
    @Test("TabSidebar")
    func snapshotTabSidebar() async throws {
        try await assertPreviewSnapshot("TabSidebar") { appModel in
            RolePlayGameKit.TabSidebar(restoresState: false)
                .environment(appModel)
        }
    }

    // snapshot-root: RolePlayGameKit::TabbedNavigation
    @Test("TabbedNavigation")
    func snapshotTabbedNavigation() async throws {
        try await assertPreviewSnapshot("TabbedNavigation") { appModel in
            RolePlayGameKit.TabbedNavigation(restoresState: false)
                .environment(appModel)
                .environment(AppWindowSizeModel())
        }
    }

    // snapshot-root: RolePlayGameKit::TabbedSplitNavigation
    @Test("TabbedSplitNavigation")
    func snapshotTabbedSplitNavigation() async throws {
        try await assertPreviewSnapshot("TabbedSplitNavigation") { appModel in
            RolePlayGameKit.TabbedSplitNavigation(restoresState: false)
                .environment(appModel)
                .environment(appModel.appNavigationModel)
                .environment(AppWindowSizeModel())
        }
    }

    // snapshot-root: RolePlayGameKit::ValidateRepairView
    @Test("ValidateRepairView")
    func snapshotValidateRepairView() async throws {
        try await assertPreviewSnapshot("ValidateRepairView") { appModel in
            RolePlayGameKit.ValidateRepairView(controller: ValidateRepairController(appModel: appModel, model: ValidateRepairModel()))
        }
    }

    private func assertPreviewSnapshot<Content: View>(
        _ name: String,
        @ViewBuilder content: (AppModel) -> Content
    ) async throws {
        let appModel = RolePlayGameKitGeneratedPreviewSnapshotTestsFixtureCache.appModel(named: name)
        assertRepositorySnapshot(
            of: content(appModel)
                .environmentSetUp(appModel)
                .environment(AppFocusModel())
                .environment(SearchBarVisibleModel())
                .cloudKitAccountChecksEnabled(false)
                .itemStateRestorationEnabled(false)
                .rolePlayDatabaseInitializationEnabled(false)
                .meshAnimationEnabled(false)
                .deterministicSnapshotEnvironment()
                .transaction { transaction in
                    transaction.animation = nil
                    transaction.disablesAnimations = true
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(.background),
            as: .screen(),
            named: name
        )
    }

@MainActor
private enum RolePlayGameKitGeneratedPreviewSnapshotTestsFixtureCache {
    private static var appModels: [String: AppModel] = [:]

    static func appModel(named name: String) -> AppModel {
        if let appModel = appModels[name] {
            return appModel
        }
        let appModel = AppModel.previewWithoutDatabase
        appModels[name] = appModel
        return appModel
    }
}
}
