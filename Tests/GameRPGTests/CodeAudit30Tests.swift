// @copyright André Trettin

#if canImport(Testing)
@preconcurrency import CoreData
@testable import CoreRPG
import Foundation
import Testing

@testable import GameRPG
@testable import MapRPG

/// A main-actor gate a test opens by hand.
@MainActor
final class Audit30Gate {
    private var continuations: [CheckedContinuation<Void, Never>] = []
    private(set) var waiting = 0

    func wait() async {
        waiting += 1
        await withCheckedContinuation { continuations.append($0) }
    }

    func open() {
        let pending = continuations
        continuations = []
        pending.forEach { $0.resume() }
    }
}

// MARK: - §3 Concurrency

@MainActor
@Suite("Code audit 30 – GameRPG concurrency")
struct CodeAudit30GameConcurrencyTests {
    @Test("A late Journal add whose cleanup hangs frees its slot after the cleanup deadline (§3.2)")
    func hungLateCleanupFreesTheSlot() async {
        let limiter = SharePlayJournalAddLimiter<Int, Int>(lateCleanupDeadline: .milliseconds(100))
        let operation = Audit30Gate()
        let removal = Audit30Gate()
        defer { removal.open() }

        let outcome = await limiter.run(for: 1, timeout: .milliseconds(20)) {
            await operation.wait()
            return 7
        } discardLateValue: { _ in
            // `GroupSessionJournal.remove` that never returns and ignores cancellation.
            await removal.wait()
            return true
        }
        guard case .timedOut = outcome else {
            Issue.record("the add should time out first")
            return
        }
        operation.open()
        #expect(await awaitCondition { removal.waiting == 1 }, "the late value is being removed")

        #expect(await awaitCondition { limiter.activeCount == 0 }, "the slot is free again")
    }

    @Test("A slower statistics reload does not publish its summary over a newer one (§3.4)")
    func supersededStatisticsReloadIsDropped() async throws {
        let store = try Audit30StatisticsStore()
        let data = GameStatisticsDataController()
        let participant = GameStatisticParticipantDraft.fixture()
        let sessionId = UUID()
        let startedAt = Date.now.addingTimeInterval(-200 * 86_400)
        try await data.beginSession(
            .fixture(id: sessionId, startedAt: startedAt, localParticipantId: participant.participantId, participants: [participant]),
            in: store.context
        )
        try await data.recordEvents(
            [(.fixture(id: UUID(), sessionId: sessionId, occurredAt: startedAt.addingTimeInterval(2_390), deduplicationKey: "audit30"), participant)],
            in: store.context
        )
        try await data.finishSession(id: sessionId, at: startedAt.addingTimeInterval(2_400), reason: .stopped, in: store.context)

        let defaults = try #require(UserDefaults(suiteName: "Audit30Statistics\(UUID().uuidString)"))
        let sut = GameStatisticsModel(defaults: defaults)
        sut.configuration.dateRange = .allTime
        let gate = Audit30Gate()
        var calls = 0
        sut.willPublishSummary = {
            calls += 1
            if calls == 1 { await gate.wait() }
        }

        // The setup reload (All Time) computes its summary and is held back.
        sut.setUp(context: store.context)
        #expect(await awaitCondition { calls == 1 })
        // A newer reload for the last 30 days publishes first.
        sut.configuration.dateRange = .lastThirtyDays
        await sut.reload()
        let newer = sut.summary
        gate.open()

        #expect(await conditionHolds(for: .milliseconds(500)) { sut.summary == newer })
        #expect(newer.sessionCount == 0, "the game is older than 30 days")
        sut.willPublishSummary = nil
        sut.configuration.dateRange = .allTime
        await sut.reload()
        #expect(sut.summary.sessionCount == 1, "the two ranges differ, so the check above means something")
    }

    @Test("Forgetting a pending audio play also forgets its retry token (§3.7)")
    func clearingAPendingPlayForgetsItsRetryToken() async throws {
        let env = try await LinkedGameEnvironment.create()
        let master = env.master
        let single = UUID()
        let other = UUID()
        master.audioPlayRetryTokens[single] = UUID()
        master.audioPlayRetryTokens[other] = UUID()

        master.clearPendingAudioPlay(single)
        #expect(master.audioPlayRetryTokens[single] == nil)

        master.clearPendingAudioPlays()
        #expect(master.audioPlayRetryTokens.isEmpty)
    }
}

// MARK: - §5 Bugs

@MainActor
@Suite("Code audit 30 – GameRPG bugs")
struct CodeAudit30GameBugTests {
    @Test("A device that played in another game keeps none of its roster, controls or features (§5.2)")
    func stoppedPlayerGameLeavesNothingBehind() async throws {
        let env = try await LinkedGameEnvironment.create()
        let player = try await env.addPlayer(named: "Guest")
        await env.ready(player)
        let root = player.root
        let ghost = PlayerGameModel(id: UUID(), type: .player, name: "Ghost")
        root.gameModel.gameRoster.players.append(ghost)
        root.gameModel.gameControl.controls.append(SharingControlModel(id: ghost.id, name: ghost.name, show: true))
        var foreignFeatures = GameFeatureModel()
        foreignFeatures.audioSharing.toggle()
        root.gameModel.gameControl.features = foreignFeatures

        await root.stopGame()

        #expect(root.gameModel.gameRoster.players.isEmpty)
        #expect(root.gameModel.gameControl.controls.isEmpty)
        #expect(root.gameModel.gameControl.features == GameFeatureModel(), "the other master's toggles are gone")
    }

    @Test("A sharing option the game master turns off reaches the players (§5.28)")
    func featureChangeIsBroadcast() async throws {
        let env = try await LinkedGameEnvironment.create()
        let player = try await env.addPlayer(named: "Guest")
        await env.ready(player)
        var features = env.masterRoot.gameModel.gameControl.features
        features.audioSharing.toggle()

        // As `startMaster` installs it; the linked environment keeps its controller apart.
        env.masterRoot.gameModel.masterController = env.master

        env.masterRoot.setFeatures(features)

        #expect(env.masterRoot.gameModel.gameControl.features == features)
        #expect(await awaitCondition { player.root.gameModel.gameControl.features == features }, "the player gets the new gate")
    }

    @Test("A remembered master code the host rejected is forgotten (§5.29)")
    func rejectedRememberedCodeIsForgotten() throws {
        let defaults = try #require(UserDefaults(suiteName: "Audit30JoinCode\(UUID().uuidString)"))
        let sut = GameJoinCodeModel(defaults: defaults, codeStorage: InMemoryJoinCodeStorage())
        sut.rememberMasterJoinCode("1234", forHost: "Table")

        sut.recordFailedJoin(code: "1234", host: "Table", failure: .unreachable)
        #expect(sut.rememberedMasterJoinCode(forHost: "Table") == "1234", "an unreachable host may accept it later")

        sut.recordFailedJoin(code: "1234", host: "Table", failure: .badCode)
        #expect(sut.rememberedMasterJoinCode(forHost: "Table") == nil, "not replayed on every tap")
    }

    @Test("Every demo message has a new counter, so later demo rounds are not dropped (§5.30)")
    func demoCountersGrow() async throws {
        let root = try await MockRoot.createGameRoot()

        let counters = (0..<6).map { _ in root.nextDemoCounter() }

        #expect(counters == counters.sorted() && Set(counters).count == counters.count, "got \(counters)")
    }

    @Test("Move Earlier in Turn Order skips cards the list hides (§5.31)")
    func moveSkipsHiddenCards() async throws {
        let fixture = try await BattleScreenFixture.make()
        let settings = fixture.root.mapRoot.mapGameControllable.battleRoundSettings
        let hidesBefore = settings.hidesHiddenAttackers
        defer { settings.hidesHiddenAttackers = hidesBefore }
        let model = fixture.controller.model
        let goblinCard = try #require(model.cardPresentations(hidingPins: []).first { $0.attacker.combatant.pinId == fixture.goblin.pinId }).id
        // The goblin stands between the two other cards.
        let goblinIndex = try #require(model.entries.map(\.id).firstIndex(of: goblinCard))
        if goblinIndex != 1 {
            fixture.screenModel.moveCard(goblinCard, by: 1 - goblinIndex, controller: fixture.controller)
        }
        try #require(model.entries.map(\.id)[1] == goblinCard)
        // The room is revealed, so only the goblin's own pin goes hidden.
        let map = try #require(fixture.root.mapRoot.gameController.gameModel.itemData[fixture.mapId] as? MapModel)
        map.entries = map.entries.map { room in
            var shown = room
            shown.isShown = true
            return shown
        }
        map.mapPins = map.mapPins.map { pin in
            guard pin.id == fixture.goblin.pinId else { return pin }
            var hidden = pin
            hidden.isShown = false
            return hidden
        }
        settings.hidesHiddenAttackers = true
        let visible = model.cardPresentations(hidingPins: fixture.controller.hiddenPinIds).map(\.id)
        try #require(visible.count == 2)

        fixture.screenModel.moveCard(visible[1], by: -1, controller: fixture.controller)

        let visibleAfter = model.cardPresentations(hidingPins: fixture.controller.hiddenPinIds).map(\.id)
        #expect(visibleAfter == [visible[1], visible[0]], "the visible cards swap")
    }
}

// MARK: - §6 Security

@MainActor
@Suite("Code audit 30 – GameRPG security")
struct CodeAudit30GameSecurityTests {
    @Test("The round announcement leaves out an attacker the game master hides (§6.2)")
    func announcementHidesHiddenAttacker() async throws {
        let fixture = try await BattleScreenFixture.make()
        let settings = fixture.root.mapRoot.mapGameControllable.battleRoundSettings
        let hidesBefore = settings.hidesHiddenAttackers
        defer { settings.hidesHiddenAttackers = hidesBefore }
        let map = try #require(fixture.root.mapRoot.gameController.gameModel.itemData[fixture.mapId] as? MapModel)
        map.mapPins = map.mapPins.map { pin in
            guard pin.id == fixture.goblin.pinId else { return pin }
            var hidden = pin
            hidden.isShown = false
            return hidden
        }
        try #require(fixture.controller.activateAttacker(fixture.goblin.id))

        settings.hidesHiddenAttackers = false
        #expect(fixture.controller.announcedAttackerName == "Goblin")

        settings.hidesHiddenAttackers = true
        #expect(fixture.controller.announcedAttackerName == nil, "the table can see the game master's screen")
    }
}

@Suite("Code audit 30 – Journal ledger")
struct CodeAudit30JournalLedgerTests {
    @Test("A snapshot taken before an upload committed does not forget that upload (§5.49)")
    func staleSnapshotKeepsTheNewUpload() {
        var ledger = SharePlayJournalLedger()
        let show = SharePlayJournalLedger.Show(slot: SharePlayJournalSlot(.photo, isPlaylist: false), itemId: UUID(), version: 1, counter: 1)
        let attachmentId = UUID()
        ledger.willUpload(show)
        ledger.didUpload(show, attachmentId: attachmentId)

        // The attachments sequence delivers a snapshot from before the add.
        ledger.reconcile(attachmentIds: [])
        #expect(ledger.publication(in: show.slot)?.attachmentId == attachmentId, "not yet seen, so not gone")
        #expect(!ledger.shouldUpload(show), "the same show is not uploaded twice")

        // Once a snapshot listed it, a later one without it means it left the Journal.
        ledger.reconcile(attachmentIds: [attachmentId])
        ledger.reconcile(attachmentIds: [])
        #expect(ledger.publication(in: show.slot) == nil)
    }
}

#if os(iOS) || os(macOS) || os(visionOS)
@Suite("Code audit 30 – 3D table seats", .tags(.table3D))
struct CodeAudit30TableSeatTests {
    @Test("Players without a table take no seat rank, so two table players never share a seat (§5.40)")
    func tablelessPlayersTakeNoRank() throws {
        let master = UUID()
        // Sorted ids, so the ranks are known: the two phones come first.
        let ids = (0..<5).map { _ in UUID() }.sorted { $0.uuidString < $1.uuidString }
        let phones = Set(ids[0..<2])
        let tablePlayers = Array(ids[2...])
        let all = [master] + ids

        let seats = tablePlayers.map { player in
            TableSeatAssignment.seat(
                localParticipantId: player,
                participantIds: all,
                masterParticipantId: master,
                tablelessParticipantIds: phones,
                playerSeatCount: 3
            )
        }

        #expect(seats.map { $0?.seatIndex } == [1, 2, 3])
        #expect(seats.allSatisfy { $0?.isSharedSeat == false })
        #expect(TableSeatAssignment.seats(participantIds: all, masterParticipantId: master, tablelessParticipantIds: phones, playerSeatCount: 3)
            .filter { phones.contains($0.key) }.isEmpty, "a phone sits nowhere")
    }

    @Test("A long dice set wraps into rows that stay on the table (§5.40)", arguments: [
        (x: 0.0, z: 2.0, degrees: 0.0),
        (x: -1.5, z: 0.5, degrees: 270.0),
        (x: 1.5, z: -0.5, degrees: 90.0)
    ])
    func longDiceSetsStayOnTheTable(seat: (x: Double, z: Double, degrees: Double)) {
        for count in [14, 20, 30] {
            let positions = TableSeatDice.positions(seatPosition: (seat.x, seat.z), rotation: seat.degrees * .pi / 180, count: count)
            let margin = TableSeatDice.spacing / 2
            #expect(positions.count == count)
            #expect(positions.allSatisfy {
                abs($0.x) <= Double(GameMetrics.tableWidth) / 2 - margin && abs($0.z) <= Double(GameMetrics.tableLength) / 2 - margin
            }, "\(count) dice")
            if seat.x != 0 {
                #expect(positions.allSatisfy { $0.z * seat.z > 0 }, "a long-side seat keeps to its half of the side")
            }
            for (index, a) in positions.enumerated() {
                for b in positions[(index + 1)...] {
                    #expect(hypot(a.x - b.x, a.z - b.z) >= TableSeatDice.spacing - 0.000_1)
                }
            }
        }
    }
}
#endif

/// An in-memory statistics store.
struct Audit30StatisticsStore {
    let container: NSPersistentContainer
    let context: NSManagedObjectContext

    @MainActor
    init() throws {
        let model = try #require(NSManagedObjectModel.mergedModel(from: [GameRPG.Resources.bundle]))
        container = NSPersistentContainer(name: "Audit30Statistics", managedObjectModel: model)
        let description = NSPersistentStoreDescription()
        description.type = NSInMemoryStoreType
        description.shouldAddStoreAsynchronously = false
        container.persistentStoreDescriptions = [description]
        var loadError: (any Error)?
        container.loadPersistentStores { _, error in loadError = error }
        if let loadError { throw loadError }
        context = container.newBackgroundContext()
    }
}

// MARK: - §8 SwiftUI / UI

@MainActor
@Suite("Code audit 30 – GameRPG UI")
struct CodeAudit30GameUITests {
    private static func title(of module: NetworkModules, in locale: Locale) -> String {
        var resource = module.localizedTitle
        resource.locale = locale
        return String(localized: resource)
    }

    @Test("Search sections follow the alphabet of every language, not a German and an English list (§8.4)")
    func searchSectionsAreSortedPerLocale() {
        for identifier in ["en", "de", "th"] {
            let locale = Locale(identifier: identifier)
            let order = SearchGlobalController.moduleOrder(locale: locale)
            let titles = order.map { Self.title(of: $0, in: locale) }
            let sorted = titles.sorted { $0.compare($1, options: [.caseInsensitive], locale: locale) == .orderedAscending }

            #expect(titles == sorted, "\(identifier)")
            #expect(Set(order) == [.adventure, .audio, .value, .dice, .map, .pdf, .photo, .rule, .space, .table, .weather])
        }
    }

    @Test("The side view toggle names the Adventure for the master and the Character for a player (§8.5)")
    func sideViewToggleNamesWhatItShows() {
        let master = GameMainTabToggleButtonView.accessibilityTitle(isMaster: true, isShown: false)
        let player = GameMainTabToggleButtonView.accessibilityTitle(isMaster: false, isShown: true)

        #expect(master.contains("Adventure"))
        #expect(player.contains("Character"))
        #expect(master != GameMainTabToggleButtonView.accessibilityTitle(isMaster: true, isShown: true))
    }

    @Test("An imported save game finds its Adventure although the file name had to replace characters (§8.2)")
    func saveGameMatchesSanitizedTitle() {
        let rise = UUID()
        let names: [(id: UUID, name: String)] = [(rise, "Rise: Dawn"), (UUID(), "Other")]

        #expect(SaveGameImportController.adventureId(for: URL(filePath: "/tmp/Rise  Dawn-20261129.gms"), names: names) == rise)
        #expect(SaveGameImportController.adventureId(for: URL(filePath: "/tmp/other-20261129.gms"), names: names) != nil)
        #expect(SaveGameImportController.adventureId(for: URL(filePath: "/tmp/Other-2026.gms"), names: names) == nil)
    }

    @Test("Showing the sidebar remembers it for the role and shows the view chosen last (§8.2)")
    func sidebarVisibilityIsRememberedPerRole() throws {
        let defaults = try #require(UserDefaults(suiteName: "Audit30Sidebar\(UUID().uuidString)"))
        let settings = AppSettingsModel(defaults: defaults)
        let screen = GameScreenModel()

        screen.setSidebarVisible(false, isMaster: false, settings: settings)
        #expect(!settings.autoShowPlayerMainTab)
        #expect(settings.autoShowMasterMainTab, "the master's choice is its own")

        screen.iOSSidebarShowsPrimaryView = false
        screen.showSelectedSidebarView(primaryModule: .adventure, allowsPrimaryView: true)
        #expect(screen.showSettingTab == .setting)
        #expect(screen.showMainTab == .none)

        screen.rememberSidebarPlacement(.bottom, isMaster: true, settings: settings)
        #expect(settings.masterSidebarPlacement == GameSidebarPlacement.bottom.rawValue)
    }
}

#endif
