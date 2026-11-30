// @copyright André Trettin

#if (os(iOS) || os(macOS) || os(visionOS)) && canImport(Testing)
import CoreGraphics
import CoreRPG
import Foundation
import Testing

@testable import GameRPG
@testable import MapRPG

@MainActor
@Suite("Code audit 31: concurrency")
struct CodeAudit31ConcurrencyTests {
    /// §3.1: a fog recomposite started for the previous map must not survive a map change, or its
    /// slow photo load can render the old map under the new map's pins.
    @Test("A map change cancels a running fog recomposite")
    func mapChangeCancelsRunningFogRender() async throws {
        let map = MapModel(id: MapModel.previewId, name: "Audit 31 map", entries: [])
        let mapRoot = MapRootModel.previewFixture(models: [map])
        let gameModel = mapRoot.mapGameControllable.gameModel
        if gameModel.items.first != map.id { gameModel.items.insert(map.id, at: 0) }
        #expect(gameModel.currentItemId == map.id)
        let game = GameTableModel(mapRoot: mapRoot, photoRoot: mapRoot.photoRoot)
        game.currentMapId = map.id

        let fogTask = game.replaceFogOfWarTask()
        await game.handleMapChange(isGameMaster: true)

        #expect(fogTask.isCancelled)
    }

    /// §3.2: a newer pin update sent during the retry back-off makes the deferred retry obsolete;
    /// resending it would apply the older position after the newer one on every receiver.
    @Test("A deferred retry superseded during its back-off is dropped, not resent")
    func supersededDeferredRetryIsDropped() {
        let sessionId = UUID()
        let controller = RPGSharePlayController()
        controller.sessionLifecycle.prepare(sessionId: sessionId)
        let pinId = UUID()
        let gameConfig = GameConfigModel(id: UUID(), state: .started, master: .empty)
        func pinUpdate(counter: Int) -> GameNetworkModel {
            GameNetworkModel(
                counter: counter,
                proxyCounter: 0,
                type: .update,
                subType: .mapPin,
                gameConfig: gameConfig,
                data: NetworkCodableDataType(id: pinId, type: .map, version: 1, data: nil)
            )
        }
        controller.deferredDeliveryQueue.enqueue(
            pinUpdate(counter: 10),
            sessionId: sessionId,
            participantId: nil,
            deliveryAttempt: 1,
            retryNotBefore: .now.advanced(by: .seconds(-1))
        )
        // Counter 11 for the same pin went out while counter 10 waited for its back-off.
        controller.stateSupersession.noteSent(pinUpdate(counter: 11), participantId: nil)

        controller.promoteDeferredDeliveries()

        #expect(controller.deferredDeliveryQueue.count == 0)
        #expect(controller.pendingSendOperations.isEmpty)
        controller.reset()
    }

    /// §3.5: "Delete All" must make a reload that is still running stale, or it republishes the
    /// numbers that were just deleted.
    @Test("A reload that was running during Delete All does not republish the deleted numbers")
    func deleteAllSupersedesRunningReload() async throws {
        let store = try Audit30StatisticsStore()
        let data = GameStatisticsDataController()
        let participant = GameStatisticParticipantDraft.fixture()
        let sessionId = UUID()
        let startedAt = Date.now.addingTimeInterval(-3_600)
        try await data.beginSession(
            .fixture(id: sessionId, startedAt: startedAt, localParticipantId: participant.participantId, participants: [participant]),
            in: store.context
        )
        try await data.recordEvents(
            [(.fixture(id: UUID(), sessionId: sessionId, occurredAt: startedAt.addingTimeInterval(2_390), deduplicationKey: "audit31"), participant)],
            in: store.context
        )
        try await data.finishSession(id: sessionId, at: startedAt.addingTimeInterval(2_400), reason: .stopped, in: store.context)

        let defaults = try #require(UserDefaults(suiteName: "Audit31Statistics\(UUID().uuidString)"))
        let sut = GameStatisticsModel(defaults: defaults)
        sut.configuration.dateRange = .allTime
        sut.setUp(context: store.context)
        #expect(await awaitCondition { sut.summary.sessionCount == 1 })

        let gate = Audit30Gate()
        sut.willPublishSummary = { await gate.wait() }
        let reload = Task { await sut.reload() }
        #expect(await awaitCondition { gate.waiting == 1 })
        sut.willPublishSummary = nil
        await sut.deleteAll()
        gate.open()
        await reload.value

        #expect(sut.summary.sessionCount == 0)
    }
}

@MainActor
@Suite("Code audit 31: GameRPG bugs")
struct CodeAudit31GameBugTests {
    /// §5.15: pins of a map without a photo are placed on the table; dragging one must move it too.
    @Test("A pin on a photo-less map can be dragged on the 3D table")
    func photoLessMapPinCanBeDragged() async throws {
        let pin = MapPinModel(id: UUID(), name: "Goblin", location: CGPoint(x: 100, y: 100))
        let map = MapModel(id: MapModel.previewId, name: "No photo", width: 1200, height: 800, mapPins: [pin])
        let mapRoot = MapRootModel.previewFixture(models: [map])
        let game = GameTableModel(mapRoot: mapRoot, photoRoot: mapRoot.photoRoot)
        game.currentMapId = map.id
        game.isGameMaster = true
        #expect(game.currentMapModel() != nil)
        #expect(game.currentMapImage == nil)

        game.pinDragEnded(pinId: pin.id, position: SIMD3<Float>(0.1, 0, 0.1))

        let moved = try #require(game.currentMapModel()?.mapPins.first(where: { $0.id == pin.id }))
        #expect(moved.location != CGPoint(x: 100, y: 100))
    }
    /// §5.16: rejections of the own Character and a companion alternate; each still reaches the cap.
    @Test("Alternating rejections of two Characters still stop both")
    func alternatingRejectionsReachTheCap() {
        let model = PlayerControllerModel()
        let own = UUID(), companion = UUID()
        let start = ContinuousClock.now
        for _ in 0..<CharacterRejectionPolicy.maximumRejections {
            _ = model.recordCharacterRejection(characterId: own, version: 1, now: start)
            _ = model.recordCharacterRejection(characterId: companion, version: 4, now: start)
        }

        #expect(!model.mayAnnounceCharacter(characterId: own, version: 1, now: start))
        #expect(!model.mayAnnounceCharacter(characterId: companion, version: 4, now: start))
    }
    /// §5.18: a late add the ledger keeps becomes the slot's attachment, so the next publication
    /// removes it, and the attachment it replaced is removed too.
    @Test("An adopted late Journal attachment is removed when the next one replaces it")
    func adoptedLateAttachmentIsRetired() async {
        let queue = SharePlayJournalPublicationQueue<Audit31Attachment>()
        let log = Audit31RemovalLog()
        let remove: @MainActor (Audit31Attachment) async -> Bool = { attachment in
            log.ids.append(attachment.id)
            return true
        }
        let first = Audit31Attachment(id: UUID())
        let late = Audit31Attachment(id: UUID())
        let next = Audit31Attachment(id: UUID())

        await queue.enqueue(for: .map, publish: { first }, remove: remove).value
        // The add timed out; its attachment arrives later and is kept.
        await queue.enqueue(for: .map, publish: { nil }, remove: remove).value
        queue.adopt(late, for: SharePlayJournalSlot(.map), remove: remove)
        await queue.enqueue(for: .map, publish: { next }, remove: remove).value

        #expect(await awaitCondition { Set(log.ids) == [first.id, late.id] })
        #expect(queue.currentAttachment(for: SharePlayJournalSlot(.map))?.id == next.id)
        queue.cancelAll()
    }
    /// §5.19: an observer only has the module list, which reports no width.
    @Test("The top menu keeps clear of the module list when nothing measured a width")
    func topMenuClearsUnmeasuredModuleList() {
        let screen = GameScreenModel()
        screen.setSidebarOtherView(true)

        #expect(screen.topMenuTrailingReservation > 0)
    }
}

private struct Audit31Attachment: Identifiable, Sendable {
    let id: UUID
}

@MainActor
private final class Audit31RemovalLog {
    var ids: [UUID] = []
}
#endif

/// CODE_AUDIT_31 §5.48: game Lows.
@MainActor
@Suite("Code audit 31: game Lows")
struct CodeAudit31GameLowTests {
    @Test("A pin photo the master refused can be asked for again")
    func refusedPinPhotoCanBeAskedAgain() async throws {
        let env = try await MultiConnectionTestEnvironment.create()
        let photoId = UUID()
        #expect(env.player1.gameModel.insertRequestedPinPhotoId(photoId))
        let refusal = env.masterRoot.gameModel.outgoingMessage(
            counter: 0,
            type: .store,
            subType: .failed,
            asMaster: true,
            data: NetworkCodableDataType(id: photoId, type: .photo, version: 1)
        )

        _ = try await env.player1.handle(refusal)

        #expect(env.player1.gameModel.insertRequestedPinPhotoId(photoId))
    }

    @Test("An Adventure without a name gets a SharePlay title")
    func sharePlayTitleFallsBack() {
        #expect(!RPGSharePlayController.activityTitle(for: "  ").isEmpty)
        #expect(RPGSharePlayController.activityTitle(for: "Crypt") == "Crypt")
    }

    @Test("A photo-less map does not count as a changed photo")
    func photoLessMapIsUnchanged() {
        #expect(!GameTableModel.photoDiffers(photoId: nil, metadataVersion: nil, metadataDegrees: nil, currentPhotoId: nil, currentVersion: nil, currentDegrees: 0))
        let photoId = UUID()
        #expect(GameTableModel.photoDiffers(photoId: photoId, metadataVersion: 2, metadataDegrees: 0, currentPhotoId: photoId, currentVersion: 1, currentDegrees: 0))
        #expect(GameTableModel.photoDiffers(photoId: photoId, metadataVersion: 1, metadataDegrees: 90, currentPhotoId: photoId, currentVersion: 1, currentDegrees: 0))
        #expect(!GameTableModel.photoDiffers(photoId: photoId, metadataVersion: 1, metadataDegrees: 0, currentPhotoId: photoId, currentVersion: 1, currentDegrees: 0))
    }

    @Test("The statistics export names the date range")
    func exportNamesDateRange() {
        let text = GameStatisticsExportController().text(from: .empty, dateRange: .lastThirtyDays)
        #expect(text.contains(GameStatisticsDateRange.lastThirtyDays.title))
    }
}

/// CODE_AUDIT_31 §8.5: the play-time heat map started every week on Sunday.
@Suite("Code audit 31: heat map weekdays")
struct CodeAudit31HeatMapWeekdayTests {
    @Test("The weekdays start on the calendar's first weekday")
    func weekdaysFollowFirstWeekday() {
        var german = Calendar(identifier: .gregorian)
        german.locale = Locale(identifier: "de_DE")
        german.firstWeekday = 2
        var american = Calendar(identifier: .gregorian)
        american.firstWeekday = 1

        #expect(GameStatisticsFormat.weekdayOrder(calendar: german) == [2, 3, 4, 5, 6, 7, 1])
        #expect(GameStatisticsFormat.weekdayOrder(calendar: american) == [1, 2, 3, 4, 5, 6, 7])
    }
}
