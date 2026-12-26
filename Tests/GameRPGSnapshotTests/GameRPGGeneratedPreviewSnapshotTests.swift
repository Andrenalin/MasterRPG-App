// @copyright André Trettin

import Foundation
import SnapshotTesting
import SwiftData
import SwiftUI
import Testing
import AdventureRPG
import AudioRPG
import CharacterRPG
import Charts
import CoreRPG
import CoreTransferable
import DiceRPG
import GroupActivities
import MapRPG
import Network
import PdfRPG
import PhotoRPG
import SpaceRPG
import TableRPG
import UIKit
import WeatherRPG
@testable import GameRPG

@MainActor
@Suite(.serialized, .snapshots, .tags(.snapshot))
struct GameRPGGeneratedPreviewSnapshotTests {
    // snapshot-root: GameRPG::ExternalGameRootView
    @Test("ExternalGameRootView")
    func snapshotExternalGameRootView() async throws {
        try await assertPreviewSnapshot("ExternalGameRootView") {
            GameRPG.ExternalGameRootView(root: .preview)
        }
    }

    // snapshot-root: GameRPG::BattleRoundWindowView
    @Test("BattleRoundWindowView")
    func snapshotBattleRoundWindowView() async throws {
        try await assertPreviewSnapshot("BattleRoundWindowView") {
            GameRPG.BattleRoundWindowView(root: .previewFixture())
        }
    }

    // snapshot-root: GameRPG::GameDiceToggleButton
    @Test("GameDiceToggleButton")
    func snapshotGameDiceToggleButton() async throws {
        try await assertPreviewSnapshot("GameDiceToggleButton") {
            GameRPG.GameDiceToggleButton()
                .environment(GameScreenModel())
        }
    }

    // snapshot-root: GameRPG::GameMainTabToggleButtonView
    @Test("GameMainTabToggleButtonView")
    func snapshotGameMainTabToggleButtonView() async throws {
        try await assertPreviewSnapshot("GameMainTabToggleButtonView") {
            GameRPG.GameMainTabToggleButtonView(isMaster: true, isShown: .constant(true))
                .padding()
                .background(.ultraThinMaterial)
        }
    }

    // snapshot-root: GameRPG::GameWindowButtonView
    @Test("GameWindowButtonView")
    func snapshotGameWindowButtonView() async throws {
        try await assertPreviewSnapshot("GameWindowButtonView") {
            GameRPG.GameWindowButtonView(
                title: NetworkModules.map.title,
                systemImage: NetworkModules.map.icon,
                module: .map,
                sceneId: SceneId.sceneId(for: .map)
            )
            .environment(ScenesManager())
            .contrastSnapshotBackground()
        }
    }

    // snapshot-root: GameRPG::IOSGameDiceToggleButtonField
    @Test("IOSGameDiceToggleButtonField")
    func snapshotIOSGameDiceToggleButtonField() async throws {
        try await assertPreviewSnapshot("IOSGameDiceToggleButtonField") {
            GameRPG.IOSGameDiceToggleButtonField()
                .environment(GameScreenModel())
                .contrastSnapshotBackground()
        }
    }

    // snapshot-root: GameRPG::GameElapsedTimerText
    @Test("IOSGameElapsedTimerText")
    func snapshotIOSGameElapsedTimerText() async throws {
        try await assertPreviewSnapshot("IOSGameElapsedTimerText") {
            GameRPG.GameElapsedTimerText(
                startDate: GamePreviewData.referenceDate.addingTimeInterval(-5_400),
                referenceDate: GamePreviewData.referenceDate
            )
        }
    }

    // snapshot-root: GameRPG::IOSGameOverlayCloseButton
    @Test("IOSGameOverlayCloseButton")
    func snapshotIOSGameOverlayCloseButton() async throws {
        try await assertPreviewSnapshot("IOSGameOverlayCloseButton") {
            GameRPG.IOSGameOverlayCloseButton()
                .environment(GameScreenModel())
                .contrastSnapshotBackground()
        }
    }

    // snapshot-root: GameRPG::IOSGameOverlayMenu
    @Test("IOSGameOverlayMenu")
    func snapshotIOSGameOverlayMenu() async throws {
        try await assertPreviewSnapshot("IOSGameOverlayMenu") {
            let root = GameRoot.previewFixture(game: .player)
            GameRPG.IOSGameOverlayMenu(
                root: root,
                playerController: PlayerController(root: root, asGameMaster: false),
                isMaster: false
            )
            .environment(GameScreenModel())
        }
    }

    // snapshot-root: GameRPG::IOSGameSidebarMenu
    @Test("IOSGameSidebarMenu")
    func snapshotIOSGameSidebarMenu() async throws {
        try await assertPreviewSnapshot("IOSGameSidebarMenu") {
            GameRPG.IOSGameSidebarMenu(isMaster: true, allowsPrimaryView: true)
                .environment(AppSettingsModel())
                .environment(GameScreenModel())
        }
    }

    // snapshot-root: GameRPG::JournalTransportStateImage
    @Test("JournalTransportStateImage")
    func snapshotJournalTransportStateImage() async throws {
        try await assertPreviewSnapshot("JournalTransportStateImage") {
            GameRPG.JournalTransportStateImage(state: .succeeded)
        }
    }

    // snapshot-root: GameRPG::LogMessagePlayersView
    @Test("LogMessagePlayersView")
    func snapshotLogMessagePlayersView() async throws {
        try await assertPreviewSnapshot("LogMessagePlayersView") {
            GameRPG.LogMessagePlayersView(
                statuses: [
                    .init(id: GamePreviewData.playerId, name: "Aria", received: true),
                    .init(id: GamePreviewData.secondPlayerId, name: "Borin", received: false)
                ],
                fallback: "No players"
            )
        }
    }

    // snapshot-root: GameRPG::LogMessageRow
    @Test("LogMessageRow")
    func snapshotLogMessageRow() async throws {
        try await assertPreviewSnapshot("LogMessageRow") {
            GameRPG.LogMessageRow(
                row: LogMessageRowModel(
                    id: 1,
                    title: "Map shared",
                    playerNames: "Aria, Borin",
                    deliveryState: .allPlayers,
                    playerStatuses: [
                        .init(id: GamePreviewData.playerId, name: "Aria", received: true),
                        .init(id: GamePreviewData.secondPlayerId, name: "Borin", received: false)
                    ],
                    sharePlayTransport: SharePlayTransportLog(
                        journal: .init(byteCount: 4_096, state: .succeeded),
                        chunked: .init(count: 3, byteCount: 12_288)
                    )
                )
            )
        }
    }

    // snapshot-root: GameRPG::LogMessageTransportView
    @Test("LogMessageTransportView")
    func snapshotLogMessageTransportView() async throws {
        try await assertPreviewSnapshot("LogMessageTransportView") {
            GameRPG.LogMessageTransportView(
                transport: SharePlayTransportLog(
                    journal: .init(byteCount: 4_096, state: .succeeded),
                    chunked: .init(count: 3, byteCount: 12_288)
                )
            )
        }
    }

    // snapshot-root: GameRPG::LogRowsSection
    @Test("LogRowsSection")
    func snapshotLogRowsSection() async throws {
        try await assertPreviewSnapshot("LogRowsSection") {
            List {
                GameRPG.LogRowsSection(logController: .preview)
            }
        }
    }

    // snapshot-root: GameRPG::MasterGameScreen
    @Test("MasterGameScreen")
    func snapshotMasterGameScreen() async throws {
        try await assertPreviewSnapshot("MasterGameScreen") {
            let root = GameRoot.previewFixture()
            GameRPG.MasterGameScreen(
                root: root,
                playerController: PlayerController(root: root, asGameMaster: true),
                adventureId: GamePreviewData.adventureId
            )
        }
    }

    // snapshot-root: GameRPG::GameWindowMenuButtonView
    // `MasterGameWindowButtonView`/`PlayerGameWindowButtonView` were merged into
    // `GameWindowMenuButtonView(isMaster:itemId:)` — see CODE_AUDIT §9.6.
    @Test("GameWindowMenuButtonView")
    func snapshotGameWindowMenuButtonView() async throws {
        try await assertPreviewSnapshot("GameWindowMenuButtonView") {
            GameRPG.GameWindowMenuButtonView(isMaster: true, itemId: GamePreviewData.adventureId)
                .environment(GameScreenModel())
                .contrastSnapshotBackground()
        }
    }

    // snapshot-root: GameRPG::MasterModuleWindowButtonView
    @Test("MasterModuleWindowButtonView")
    func snapshotMasterModuleWindowButtonView() async throws {
        try await assertPreviewSnapshot("MasterModuleWindowButtonView") {
            GameRPG.MasterModuleWindowButtonView(valueType: .map)
                .contrastSnapshotBackground()
        }
    }

    // snapshot-root: GameRPG::MasterModuleWindowMenu
    @Test("MasterModuleWindowMenu")
    func snapshotMasterModuleWindowMenu() async throws {
        try await assertPreviewSnapshot("MasterModuleWindowMenu") {
            GameRPG.MasterModuleWindowMenu(adventureId: GamePreviewData.adventureId)
                .environment(GameScreenModel())
                .contrastSnapshotBackground()
        }
    }

    // snapshot-root: GameRPG::MasterOverlayMenu
    @Test("MasterOverlayMenu")
    func snapshotMasterOverlayMenu() async throws {
        try await assertPreviewSnapshot("MasterOverlayMenu") {
            let root = GameRoot.previewFixture()
            GameRPG.MasterOverlayMenu(
                root: root,
                adventureId: GamePreviewData.adventureId,
                playerController: PlayerController(root: root, asGameMaster: true)
            )
            .environment(GameScreenModel())
        }
    }

    // snapshot-root: GameRPG::MasterSideMenu
    @Test("MasterSideMenu")
    func snapshotMasterSideMenu() async throws {
        try await assertPreviewSnapshot("MasterSideMenu") {
            GameRPG.MasterSideMenu(root: .previewFixture(), adventureId: GamePreviewData.adventureId)
                .environment(GameScreenModel())
                .contrastSnapshotBackground()
        }
    }

    // snapshot-root: GameRPG::OnlyGameView
    @Test("OnlyGameView")
    func snapshotOnlyGameView() async throws {
        try await assertPreviewSnapshot("OnlyGameView") {
            GameRPG.OnlyGameView(root: .previewFixture(), adventureId: GamePreviewData.adventureId)
                .environment(screenModel(mainTab: .game))
                .contrastSnapshotBackground()
        }
    }

    // snapshot-root: GameRPG::OnlyPlayerGameView
    @Test("OnlyPlayerGameView")
    func snapshotOnlyPlayerGameView() async throws {
        try await assertPreviewSnapshot("OnlyPlayerGameView") {
            GameRPG.OnlyPlayerGameView(root: .previewFixture(game: .player))
                .environment(screenModel(mainTab: .game))
                .contrastSnapshotBackground()
        }
    }

    // snapshot-root: GameRPG::OverlayGameLayout
    @Test("OverlayGameLayout")
    func snapshotOverlayGameLayout() async throws {
        try await assertPreviewSnapshot("OverlayGameLayout") {
            ZStack {
                    Rectangle().fill(Color.black.gradient)
                        .ignoresSafeArea()
            
                    GameRPG.OverlayGameLayout(root: .preview, hideDice: false) {
                        HStack {
                            Spacer()
                            Button { } label: {
                                Image(systemName: "xmark")
                            }
            #if !os(tvOS)
                            .buttonStyle(.borderedProminent)
            #endif
                        }
                    } sideOverlay: {
                        RoundedRectangle(cornerRadius: 16).fill(Color.red.gradient)
                            .frame(width: 200)
                    } moduleMenuOverlay: {
                        EmptyView()
                    } toolBarOverlay: {
                        Button { } label: {
                            Image(systemName: "eraser")
                        }
            #if !os(tvOS)
                        .buttonStyle(.borderedProminent)
            #endif
                    }
                    .environment(GameScreenModel())
                    .environment(DiceDisplayModel())
                    .environment(AppGameStateModel())
                    .preferredColorScheme(.dark)
                }
        }
    }

    // snapshot-root: GameRPG::OverlayGameMenu
    @Test("OverlayGameMenu")
    func snapshotOverlayGameMenu() async throws {
        try await assertPreviewSnapshot("OverlayGameMenu") {
            let root = GameRoot.previewFixture()
            VStack {
                GameRPG.OverlayGameMenu(
                    root: root,
                    playerController: PlayerController(root: root, asGameMaster: true),
                    isMaster: true
                )
                    .environment(GameScreenModel())
                    .padding()
            }
            .background(Color.brown)
        }
    }

    // snapshot-root: GameRPG::PlayerGameScreen
    @Test("PlayerGameScreen")
    func snapshotPlayerGameScreen() async throws {
        try await assertPreviewSnapshot("PlayerGameScreen") {
            let root = GameRoot.previewFixture(game: .player)
            GameRPG.PlayerGameScreen(
                root: root,
                playerController: PlayerController(root: root, asGameMaster: false)
            )
        }
    }

    // snapshot-root: GameRPG::PlayerOverlayMenu
    @Test("PlayerOverlayMenu")
    func snapshotPlayerOverlayMenu() async throws {
        try await assertPreviewSnapshot("PlayerOverlayMenu") {
            let root = GameRoot.previewFixture(game: .player)
            GameRPG.PlayerOverlayMenu(
                root: root,
                playerController: PlayerController(root: root, asGameMaster: false)
            )
            .environment(GameScreenModel())
        }
    }

    // snapshot-root: GameRPG::TabGameView
    @Test("TabGameView")
    func snapshotTabGameView() async throws {
        try await assertPreviewSnapshot("TabGameView") {
            GameRPG.TabGameView(root: .previewFixture(), adventureId: GamePreviewData.adventureId)
                .environment(screenModel(mainTab: .game))
                .contrastSnapshotBackground()
        }
    }

    // snapshot-root: GameRPG::TabPlayerGameView
    @Test("TabPlayerGameView")
    func snapshotTabPlayerGameView() async throws {
        try await assertPreviewSnapshot("TabPlayerGameView") {
            GameRPG.TabPlayerGameView(root: .previewFixture(game: .player))
                .environment(screenModel(mainTab: .game))
                .contrastSnapshotBackground()
        }
    }

    // snapshot-root: GameRPG::TabSecondGameView
    @Test("TabPlayerSecondGameView")
    func snapshotTabPlayerSecondGameView() async throws {
        try await assertPreviewSnapshot("TabPlayerSecondGameView") {
            GameRPG.TabSecondGameView(root: .previewFixture(game: .player), isPlayer: true)
                .environment(screenModel(settingTab: .dice))
                .contrastSnapshotBackground()
        }
    }

    // snapshot-root: GameRPG::TabSecondGameView
    @Test("TabSecondGameView")
    func snapshotTabSecondGameView() async throws {
        try await assertPreviewSnapshot("TabSecondGameView") {
            GameRPG.TabSecondGameView(root: .previewFixture())
                .environment(screenModel(settingTab: .dice))
                .contrastSnapshotBackground()
        }
    }

    // snapshot-root: GameRPG::GameRootView
    @Test("GameRootView")
    func snapshotGameRootView() async throws {
        try await assertPreviewSnapshot("GameRootView") {
            GameRPG.GameRootView(root: .preview)
        }
    }

    // snapshot-root: GameRPG::GameStatisticsEntryLabel
    @Test("GameStatisticsEntryLabel")
    func snapshotGameStatisticsEntryLabel() async throws {
        try await assertPreviewSnapshot("GameStatisticsEntryLabel") {
            GameRPG.GameStatisticsEntryLabel(sessionCount: 12)
                .padding()
        }
    }

    // snapshot-root: GameRPG::SearchDetailView
    @Test("SearchDetailView")
    func snapshotSearchDetailView() async throws {
        try await assertPreviewSnapshot("SearchDetailView") {
            GameRPG.SearchDetailView(root: GameRoot.preview, navigator: Navigator(configuration: NavigationConfiguration()))
        }
    }

    // snapshot-root: GameRPG::SearchListView
    @Test("SearchListView")
    func snapshotSearchListView() async throws {
        try await assertPreviewSnapshot("SearchListView") {
            GameRPG.SearchListView(root: GameRoot.preview, searchController: SearchGlobalController(root: GameRoot.preview, searchText: "T"))
        }
    }

    // snapshot-root: GameRPG::SearchResultRow
    @Test("SearchResultRow")
    func snapshotSearchResultRow() async throws {
        try await assertPreviewSnapshot("SearchResultRow") {
            List {
                GameRPG.SearchResultRow(
                    result: SearchResult(
                        itemId: GamePreviewData.searchItemId,
                        itemName: "Dragon's Lair",
                        module: .adventure,
                        category: .entry,
                        entryId: nil,
                        entryName: nil,
                        matchedContent: "A dangerous cave filled with treasure and a fearsome dragon guarding its hoard.",
                        relevanceScore: 85
                    ),
                    root: .previewFixture()
                )
            }
        }
    }

    // snapshot-root: GameRPG::SearchRootView
    @Test("SearchRootView")
    func snapshotSearchRootView() async throws {
        try await assertPreviewSnapshot("SearchRootView") {
            GameRPG.SearchRootView(root: GameRoot.preview, navigator: Navigator(configuration: NavigationConfiguration()))
        }
    }

    // snapshot-root: GameRPG::BrowserRowView
    @Test("BrowserRowView")
    func snapshotBrowserRowView() async throws {
        try await assertPreviewSnapshot("BrowserRowView") {
            GameRPG.BrowserRowView(
                root: .previewFixture(game: .player),
                playerNetworkControllable: PlayerNetworkController(name: "Aria"),
                model: BrowserGameModel(
                    id: GamePreviewData.masterId,
                    endpointName: "Morgan.MasterRPG",
                    connectionMode: .observer
                )
            )
        }
    }

    // snapshot-root: GameRPG::BrowserView
    @Test("BrowserView")
    func snapshotBrowserView() async throws {
        try await assertPreviewSnapshot("BrowserView") {
            GameRPG.BrowserView(
                root: .preview,
                playerNetworkControllable: PlayerNetworkController(name: "Test"),
                startsServices: false
            )
        }
    }

    // snapshot-root: GameRPG::MasterStartView
    @Test("MasterStartView")
    func snapshotMasterStartView() async throws {
        try await assertPreviewSnapshot("MasterStartView") {
            GameRPG.MasterStartView(root: .preview)
                .padding(30)
                .environment(AppSettingsModel())
        }
    }

    // snapshot-root: GameRPG::PlayerStartView
    @Test("PlayerStartView")
    func snapshotPlayerStartView() async throws {
        try await assertPreviewSnapshot("PlayerStartView") {
            GameRPG.PlayerStartView(root: .preview)
                .environment(AppGameStateModel())
                .environment(ScenesManager())
        }
    }

    // snapshot-root: GameRPG::SearchProxyView
    @Test("SearchProxyView")
    func snapshotSearchProxyView() async throws {
        try await assertPreviewSnapshot("SearchProxyView") {
            GameRPG.SearchProxyView(root: .preview, startsServices: false)
        }
    }

    // snapshot-root: GameRPG::SelectedAdventureView
    @Test("SelectedAdventureView")
    func snapshotSelectedAdventureView() async throws {
        try await assertPreviewSnapshot("SelectedAdventureView") {
            GameRPG.SelectedAdventureView(root: .preview)
        }
    }

    // snapshot-root: GameRPG::SelectedPlayerView
    @Test("SelectedPlayerView")
    func snapshotSelectedPlayerView() async throws {
        try await assertPreviewSnapshot("SelectedPlayerView") {
            GameRPG.SelectedPlayerView(root: .preview)
        }
    }

    // snapshot-root: GameRPG::SharePlayButton
    @Test("SharePlayButton")
    func snapshotSharePlayButton() async throws {
        try await assertPreviewSnapshot("SharePlayButton") {
            GameRPG.SharePlayButton("Start SharePlay", activity: RPGActivity(adventureTitle: "Preview Adventure"))
        }
    }

    // snapshot-root: GameRPG::GameCenterStatusView
    @Test("GameCenterStatusView")
    func snapshotGameCenterStatusView() async throws {
        try await assertPreviewSnapshot("GameCenterStatusView") {
            let model = GameCenterModel()
            GameRPG.GameCenterStatusView(model: model, controller: GameCenterController(model: model))
                .padding()
        }
    }

    // snapshot-root: GameRPG::GameStatisticsActivityChart
    @Test("GameStatisticsActivityChart")
    func snapshotGameStatisticsActivityChart() async throws {
        try await assertPreviewSnapshot("GameStatisticsActivityChart") {
            let summary = GameStatisticsPreviewController().summary(
                referenceDate: GamePreviewData.referenceDate,
                calendar: GamePreviewData.calendar
            )
            GameRPG.GameStatisticsActivityChart(points: summary.activity, metric: .duration)
                .padding()
        }
    }

    // snapshot-root: GameRPG::GameStatisticsCategoryBarChart
    @Test("GameStatisticsCategoryBarChart")
    func snapshotGameStatisticsCategoryBarChart() async throws {
        try await assertPreviewSnapshot("GameStatisticsCategoryBarChart") {
            let summary = GameStatisticsPreviewController().summary(
                referenceDate: GamePreviewData.referenceDate,
                calendar: GamePreviewData.calendar
            )
            GameRPG.GameStatisticsCategoryBarChart(section: .characters, points: summary.characters, metric: .duration)
                .padding()
        }
    }

    // snapshot-root: GameRPG::GameStatisticsChartCard
    @Test("GameStatisticsChartCard")
    func snapshotGameStatisticsChartCard() async throws {
        try await assertPreviewSnapshot("GameStatisticsChartCard") {
            GameRPG.GameStatisticsChartCard(title: "Activity", systemImage: "chart.xyaxis.line") {
                Text(verbatim: "12 games across 42 hours")
                    .foregroundStyle(.secondary)
            }
            .padding()
        }
    }

    // snapshot-root: GameRPG::GameStatisticsCountBarChart
    @Test("GameStatisticsCountBarChart")
    func snapshotGameStatisticsCountBarChart() async throws {
        try await assertPreviewSnapshot("GameStatisticsCountBarChart") {
            let summary = GameStatisticsPreviewController().summary(
                referenceDate: GamePreviewData.referenceDate,
                calendar: GamePreviewData.calendar
            )
            GameRPG.GameStatisticsCountBarChart(section: .sharedContent, points: summary.modules)
                .padding()
        }
    }

    // snapshot-root: GameRPG::GameStatisticsCustomizationRow
    @Test("GameStatisticsCustomizationRow")
    func snapshotGameStatisticsCustomizationRow() async throws {
        try await assertPreviewSnapshot("GameStatisticsCustomizationRow") {
            List {
                GameRPG.GameStatisticsCustomizationRow(section: .activity, model: .previewFixture())
            }
        }
    }

    // snapshot-root: GameRPG::GameStatisticsCustomizationView
    @Test("GameStatisticsCustomizationView")
    func snapshotGameStatisticsCustomizationView() async throws {
        try await assertPreviewSnapshot("GameStatisticsCustomizationView") {
            NavigationStack {
                GameRPG.GameStatisticsCustomizationView(model: .previewFixture())
            }
        }
    }

    // snapshot-root: GameRPG::GameStatisticsDashboardView
    @Test("GameStatisticsDashboardView")
    func snapshotGameStatisticsDashboardView() async throws {
        try await assertPreviewSnapshot("GameStatisticsDashboardView") {
            let gameCenterModel = GameCenterModel()
            NavigationStack {
                GameRPG.GameStatisticsDashboardView(
                    model: .previewFixture(),
                    gameCenterModel: gameCenterModel,
                    gameCenterController: GameCenterController(model: gameCenterModel)
                )
            }
        }
    }

    // snapshot-root: GameRPG::GameStatisticsDiceChart
    @Test("GameStatisticsDiceChart")
    func snapshotGameStatisticsDiceChart() async throws {
        try await assertPreviewSnapshot("GameStatisticsDiceChart") {
            let summary = GameStatisticsPreviewController().summary(
                referenceDate: GamePreviewData.referenceDate,
                calendar: GamePreviewData.calendar
            )
            GameRPG.GameStatisticsDiceChart(points: summary.diceOutcomes)
                .padding()
        }
    }

    // snapshot-root: GameRPG::GameStatisticsHighlightCard
    @Test("GameStatisticsHighlightCard")
    func snapshotGameStatisticsHighlightCard() async throws {
        try await assertPreviewSnapshot("GameStatisticsHighlightCard") {
            GameRPG.GameStatisticsHighlightCard(title: "Play Time", value: "42 hr 30 min", systemImage: "clock")
                .padding()
        }
    }

    // snapshot-root: GameRPG::GameStatisticsHighlightsView
    @Test("GameStatisticsHighlightsView")
    func snapshotGameStatisticsHighlightsView() async throws {
        try await assertPreviewSnapshot("GameStatisticsHighlightsView") {
            GameRPG.GameStatisticsHighlightsView(
                summary: GameStatisticsPreviewController().summary(
                    referenceDate: GamePreviewData.referenceDate,
                    calendar: GamePreviewData.calendar
                )
            )
            .padding()
        }
    }

    // snapshot-root: GameRPG::GameStatisticsNetworkChart
    @Test("GameStatisticsNetworkChart")
    func snapshotGameStatisticsNetworkChart() async throws {
        try await assertPreviewSnapshot("GameStatisticsNetworkChart") {
            let summary = GameStatisticsPreviewController().summary(
                referenceDate: GamePreviewData.referenceDate,
                calendar: GamePreviewData.calendar
            )
            GameRPG.GameStatisticsNetworkChart(points: summary.network, byteCount: summary.payloadByteCount)
                .padding()
        }
    }

    // snapshot-root: GameRPG::GameStatisticsNoChartDataView
    @Test("GameStatisticsNoChartDataView")
    func snapshotGameStatisticsNoChartDataView() async throws {
        try await assertPreviewSnapshot("GameStatisticsNoChartDataView") {
            GameRPG.GameStatisticsNoChartDataView()
        }
    }

    // snapshot-root: GameRPG::GameStatisticsPreviewDashboardView
    @Test("GameStatisticsPreviewDashboardView")
    func snapshotGameStatisticsPreviewDashboardView() async throws {
        try await assertPreviewSnapshot("GameStatisticsPreviewDashboardView") {
            GameRPG.GameStatisticsPreviewDashboardView(
                summary: GameStatisticsPreviewController().summary(
                    referenceDate: GamePreviewData.referenceDate,
                    calendar: GamePreviewData.calendar
                ),
                collectionEnabled: true
            )
            .padding()
        }
    }

    // snapshot-root: GameRPG::GameStatisticsPreviewHeader
    @Test("GameStatisticsPreviewHeader")
    func snapshotGameStatisticsPreviewHeader() async throws {
        try await assertPreviewSnapshot("GameStatisticsPreviewHeader") {
            GameRPG.GameStatisticsPreviewHeader(collectionEnabled: true)
                .padding()
        }
    }

    // snapshot-root: GameRPG::GameStatisticsPreviewSessionsView
    @Test("GameStatisticsPreviewSessionsView")
    func snapshotGameStatisticsPreviewSessionsView() async throws {
        try await assertPreviewSnapshot("GameStatisticsPreviewSessionsView") {
            GameRPG.GameStatisticsPreviewSessionsView(
                sessions: GameStatisticsPreviewController().summary(
                    referenceDate: GamePreviewData.referenceDate,
                    calendar: GamePreviewData.calendar
                ).recentSessions
            )
            .padding()
        }
    }

    // snapshot-root: GameRPG::GameStatisticsRecentSessionsView
    @Test("GameStatisticsRecentSessionsView")
    func snapshotGameStatisticsRecentSessionsView() async throws {
        try await assertPreviewSnapshot("GameStatisticsRecentSessionsView") {
            let model = GameStatisticsModel.previewFixture()
            NavigationStack {
                GameRPG.GameStatisticsRecentSessionsView(sessions: model.summary.recentSessions, model: model)
            }
            .padding()
        }
    }

    // snapshot-root: GameRPG::GameStatisticsScheduleChart
    @Test("GameStatisticsScheduleChart")
    func snapshotGameStatisticsScheduleChart() async throws {
        try await assertPreviewSnapshot("GameStatisticsScheduleChart") {
            let summary = GameStatisticsPreviewController().summary(
                referenceDate: GamePreviewData.referenceDate,
                calendar: GamePreviewData.calendar
            )
            GameRPG.GameStatisticsScheduleChart(points: summary.schedule)
                .padding()
        }
    }

    // snapshot-root: GameRPG::GameStatisticsSectionView
    @Test("GameStatisticsSectionView")
    func snapshotGameStatisticsSectionView() async throws {
        try await assertPreviewSnapshot("GameStatisticsSectionView") {
            GameRPG.GameStatisticsSectionView(
                section: .dice,
                summary: GameStatisticsPreviewController().summary(
                    referenceDate: GamePreviewData.referenceDate,
                    calendar: GamePreviewData.calendar
                ),
                metric: .duration
            )
            .padding()
        }
    }

    // snapshot-root: GameRPG::GameStatisticsSelectionLabel
    @Test("GameStatisticsSelectionLabel")
    func snapshotGameStatisticsSelectionLabel() async throws {
        try await assertPreviewSnapshot("GameStatisticsSelectionLabel") {
            GameRPG.GameStatisticsSelectionLabel(title: "Jul 15, 2026", value: "4 hr 15 min")
        }
    }

    // snapshot-root: GameRPG::GameStatisticsSessionRow
    @Test("GameStatisticsSessionRow")
    func snapshotGameStatisticsSessionRow() async throws {
        try await assertPreviewSnapshot("GameStatisticsSessionRow") {
            let sessions = GameStatisticsPreviewController().summary(
                referenceDate: GamePreviewData.referenceDate,
                calendar: GamePreviewData.calendar
            ).recentSessions
            if let session = sessions.first {
                GameRPG.GameStatisticsSessionRow(session: session)
                    .padding()
            }
        }
    }

    /// The game views draw their content only while their side panel is open.
    private func screenModel(mainTab: NetworkModules = .none, settingTab: NetworkModules = .none) -> GameScreenModel {
        let model = GameScreenModel()
        model.showMainTab = mainTab
        model.showSettingTab = settingTab
        return model
    }

    private func assertPreviewSnapshot<Content: View>(
        _ name: String,
        @ViewBuilder content: () -> Content
    ) async throws {
        let container = try await GameRPGGeneratedPreviewSnapshotTestsFixtureCache.modelContainer()
        assertRepositorySnapshot(
            of: content()
                .modifier(MockRootViewModifier(root: .previewFixture()))
                .environment(AppFocusModel())
                .environment(SearchBarVisibleModel())
                .modelContainer(container)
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
}

@MainActor
private enum GameRPGGeneratedPreviewSnapshotTestsFixtureCache {
    private static var cachedContainer: ModelContainer?

    static func modelContainer() async throws -> ModelContainer {
        if let cachedContainer {
            return cachedContainer
        }
        let container = try await MockData.makeSharedContext()
        cachedContainer = container
        return container
    }
}
