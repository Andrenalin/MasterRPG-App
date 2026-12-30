// @copyright André Trettin

#if os(iOS) || os(macOS) || os(visionOS)
import CoreRPG
import Foundation
import MapRPG
import PhotoRPG
import RealityKit
import SwiftUI
import WeatherRPG
import os.log

#if os(visionOS)
import Combine
import DiceRPG
import TabletopKit
#endif

// The table's scene types: the TabletopKit volume on visionOS, the camera-based table on iOS and
// macOS. Distinct class names, so a cross-platform edit can't confuse the two.
// See CODE_AUDIT_19 §9.9.
#if os(visionOS)
typealias TableGameSetup = GameSetup
typealias TableGameRenderer = GameRenderer
#else
typealias TableGameSetup = PortableGameSetup
typealias TableGameRenderer = PortableGameRenderer
#endif

@Observable @MainActor
final class GameTableModel: Sendable {
    let renderer: TableGameRenderer
    let setup: TableGameSetup

#if os(visionOS)
    let tabletopGame: TabletopGame
    let observer: GameObserver
    /// The `(session, seat)` pair most recently submitted via `claimSeat` in
    /// `assignSeatsForSharePlay` — see that method's own `claimSeatIfNeeded`
    /// helper for why a redundant identical claim needs to be suppressed,
    /// not just deduplicated for its own sake: `GroupSession.
    /// $activeParticipants` replays its *current* roster immediately when
    /// `setupSeatAssignment`'s own participant-change observation loop
    /// starts, firing `updateSeatsForParticipantChange` again right after the
    /// initial claim even though nothing actually changed. Resubmitting
    /// `claimSeat` for the same seat before the first request has been
    /// reconciled through TabletopKit's SharePlay sync layer corrupts the
    /// shared-simulation role/template negotiation and crashes with "Could
    /// not find static equipment with identifier: ...".
    var lastRequestedSeatAssignment: (sessionId: UUID, seatId: TableSeatIdentifier)?

    // State backing the visionOS-only extensions in GameTableModel+RenderingReadiness.swift,
    // GameTableModel+Seating.swift and GameTableModel+Dice.swift. Kept here — rather than in
    // those extensions — because Swift extensions cannot declare stored properties.

    /// Pending continuation and RealityKit subscription from `waitForFirstRenderedFrame()`.
    /// Torn down either by the scene's own next `SceneEvents.Update` or by cancellation of the
    /// awaiting `Task` — an uncancellable wait here would otherwise leak the subscription and
    /// hang forever if the view is dismissed before any frame renders.
    @ObservationIgnored
    var pendingRenderWaitContinuation: CheckedContinuation<Void, Never>?
    @ObservationIgnored
    var pendingRenderWaitSubscription: (any Cancellable)?

    /// The number of focused dice `applyDiceRoll` could not mirror onto the table: more of a type
    /// than a seat has slots for (`GameSetup.maxDicePerType`), or a type with no mesh (only d20 and
    /// d6 exist). `nil` when the whole set mirrored. Surfaced by `GameTableView`.
    var diceOverflowCount: Int?

    /// The dice groups — a seat's dice, or one guest's — that have been rolled and lie still, so
    /// their result popover is up. This device's own seat is among them before a roll, too. Kept up to date by `updateDiceResults(snapshot:visualState:)`
    /// on every frame.
    var shownDiceGroups: Set<TableDiceGroup> = []
    /// The dice of the players without a table, at the guest seat: who has which dice of that
    /// seat's pool. Every device derives it from the rolls it knows (`applyGuestRolls(_:)`).
    var guestGroups: [TableGuestDice.Group] = [] {
        didSet { diceMayBeMoving = true }
    }
    /// The game master's last dice while the master rolls from a device without the 3D table:
    /// they lie at the master's own seat (south), from that seat's pool, and stay there until
    /// the master rolls again. Not part of `guestGroups`, so no guest can take their slots.
    var masterGuestGroup: TableGuestDice.Group? {
        didSet { diceMayBeMoving = true }
    }
    /// Whether a die may have moved or changed since every dice group last settled: set by every
    /// table action and interaction and by new guest rolls, cleared by the frame callback once
    /// every group is settled. While it is `false` the per-frame scan runs only every
    /// `TableDiceRest.idleScanInterval`. See CODE_AUDIT_29 §7.4.
    @ObservationIgnored var diceMayBeMoving = true
    /// When the frame callback last scanned the dice groups.
    @ObservationIgnored var lastDiceResultScan: ContinuousClock.Instant?
    /// The players sitting at each seat, with the player id their game messages carry (the dice
    /// are looked up by it) and the name for display. Learned from SharePlay (see
    /// `RPGSharePlayController.refreshSeatPlayerNames()`); several players can share a seat.
    /// See CODE_AUDIT_29 §5.7.
    var seatPlayers: [TableSeatIdentifier: [TableSeatPlayer]] = [:]
    /// Where each dice group's result popover stands.
    @ObservationIgnored
    var diceResultPopovers: [TableDiceGroup: TablePopoverAnchor] = [:]
    /// Since when each group's dice have been lying still with the same values.
    @ObservationIgnored
    var diceRestingSince: [TableDiceGroup: (values: [Int], start: ContinuousClock.Instant)] = [:]
    /// The dice sheet `applyDiceRoll` last mirrored onto the local seat, and which of its dice
    /// each table die stands for, so a die tossed by hand can be rolled by its sheet.
    @ObservationIgnored
    var mirroredSheet: (diceId: UUID, dieIds: [EquipmentIdentifier: UUID])?
    /// The value the sheet gave each die tossed by hand. `applyDiceRoll` leaves such a die to
    /// its toss for as long as the sheet still has that value, instead of lining it up again.
    @ObservationIgnored
    var handTossedDice: [EquipmentIdentifier: Int] = [:]
    /// Builds the d6 materials a new `TableDieColors` needs and puts them on the dice; a newer
    /// set of colors replaces it (`applyDieColors(_:)`).
    @ObservationIgnored
    var dieColorTask: Task<Void, Never>?
    /// The dice module, which rolls a die tossed by hand.
    @ObservationIgnored
    weak var diceRoot: DiceRootModel?

    /// Re-mirrors the focused dice set once the local player's seat claim lands. A claim is a
    /// synced TabletopKit action that is only confirmed asynchronously, so `applyDiceRoll` can
    /// find no `localSeat` when `GameTableView` first calls it; `GameObserver.playerChangedSeats`
    /// runs this afterwards. The model owns this closure, so it must never capture the view (a
    /// SwiftUI view value holds `@State` storage that holds this model — a retain cycle).
    var applyFocusedDiceRollForLocalSeat: (() -> Void)?
    /// The seat the local player claimed last, as `GameObserver.playerChangedSeats` reported it.
    @ObservationIgnored
    var lastOrientedSeat: TableSeatIdentifier?
    /// The local seat the last frame's snapshot had, to find its changes. See `turnTableWhenLocalSeatChanged(to:)`.
    @ObservationIgnored
    var lastSnapshotLocalSeat: TableSeatIdentifier?
    /// The seat `applyDiceRoll` last laid this device's dice out at, so a seat change clears
    /// the old one. See `TableSeatAssignment.seatLeftWithDice(previous:current:guestSeat:)`.
    @ObservationIgnored
    var ownDiceSeat: TableSeatIdentifier?
    /// Asks the SharePlay session live whether the system seats the local participant; set by
    /// `RPGSharePlayController` once seating is set up. It must capture the controller weakly.
    @ObservationIgnored
    var systemSeatPlacement: (() -> Bool)?
    /// `true` while the system itself seats the local participant (a spatial Persona with a seat
    /// of TabletopKit's spatial template): it turns the shared volume toward that seat, so the
    /// table must not be turned a second time. Otherwise `orientTableToLocalSeat()` does it.
    /// Set by `RPGSharePlayController` from `SystemCoordinator.localParticipantStates`.
    var isLocalSeatPlacedBySystem = false {
        didSet {
            guard isLocalSeatPlacedBySystem != oldValue else { return }
            orientTableToLocalSeat()
        }
    }
#endif

    /// The game master's weather in 3D over the map. See `GameTableModel+Weather.swift`.
    @ObservationIgnored
    let weatherEffect = WeatherTableEffect()

    // References to root models for accessing game controllers.
    let mapRoot: MapRootModel
    let photoRoot: PhotoRootModel
    /// Opening a village, a house or an area from the shown map, and the next map of a landscape.
    @ObservationIgnored
    private(set) lazy var drilldown = MapDrilldownModel(root: mapRoot)
    /// The pictures of the textures of the current map's walls, doors and windows, put on their faces on the board.
    let structureTextures = MapStructureTextureStore()

    /// The map editor, when this table is its 3D view. Such a table shows the editor's working
    /// copy instead of the game's current map, reads the library photos and never touches the
    /// game or the network. What the game master does on it (rooms, doors, pins) is done in the
    /// editor through this link, and the table draws itself again when the editor changes
    /// (`GameTableView(root:previewLink:)`).
    var previewLink: MapTablePreviewLink? {
        didSet { setup.board.playsVideoSound = previewLink == nil }
    }
    var isPreview: Bool { previewLink != nil }
    /// The editor's working copy, which the preview shows.
    var previewMap: MapModel? { previewLink?.map }
    /// The editor revision the table last drew, so a revision it caused itself is not drawn twice.
    @ObservationIgnored var drawnPreviewRevision: Int?

    var currentMapId: UUID?
    var currentMapImage: AKImage?
    /// The playable video of an animated map (`currentMapImage` is its poster frame).
    var currentMapVideo: PhotoVideoSource?
    var currentMapDegrees: Double = 0
    var networkActions: NetworkActions?
    var isGameMaster = false
    /// What door, room and light taps do in a Solo Game, whose host plays and sees what the players see; `nil` otherwise.
    @ObservationIgnored
    var solo: MapCoMasterActions?
    /// The names of places standing over the table. See `GameTableModel+Fixtures.swift`.
    var callouts: [TableCallout] = []
    /// Where the arrow of each callout ends, in the pin container's space.
    var calloutPositions: [UUID: SIMD3<Float>] = [:]
#if os(visionOS)
    /// One anchor per callout, which stands its attachment on the table.
    @ObservationIgnored
    var calloutAnchors: [UUID: TablePopoverAnchor] = [:]
#else
    /// Where each callout points in the table view. Recomputed every rendered frame.
    var calloutPoints: [UUID: CGPoint] = [:]
#endif

    // MARK: - Shared toolbar state (`GameToolBarSession`)

    /// The hex scale the toolbar's slider shows while it is dragged; applied to the map by
    /// `commitHexScale()` when the slider is released. See CODE_AUDIT_21 §5.19.
    var pendingHexScale: Double?

    /// The game toolbar's "Share Map" state, shared with the 2D map through the map root, so
    /// pausing broadcasting of toolbar-driven edits (added pins, pointer moves) in one mode
    /// pauses it in the other. On by default.
    var isStreaming: Bool {
        get { mapRoot.rootModel.isMapStreaming }
        set { mapRoot.rootModel.isMapStreaming = newValue }
    }
    /// Local GM preview of how the board reads in another role, same as the
    /// 2D map's display mode. Purely a rendering lens — it never changes
    /// what's actually shared; see `renderIsGameMaster`.
    var displayMode: MapDisplayMode = .master {
        didSet {
            guard oldValue != displayMode else { return }
            // A Solo Game's players' view is not the game master's own choice.
            if isGameMaster, !isPreview, solo == nil {
                // Kept on the map root so a 2D↔3D toggle keeps it. See CODE_AUDIT_19 §5.17.
                mapRoot.rootModel.gameDisplayMode = displayMode
            }
            replaceFogOfWarTask()
            // The pin filter reads the same render role as the fog, so the tokens follow the
            // lens at once instead of at the next unrelated sync. See CODE_AUDIT_28 §5.15.
            syncPawnsWithMapPins()
        }
    }
    var lastPinScale: CGFloat = 1
    var lastHexScale: Double = 0
    var lastIsHexMap: Bool = false

    /// The local player's own pin id (== the player's game id); nil on the master.
    var playerPinId: UUID?
    /// Set by `assignSeatsForSharePlay` to the party's player count whenever there are (or may be)
    /// more players than the table's non-master seats (`PlayerSeat.playerSeatCount`), meaning
    /// this device's seat, and that seat's dice pool, may be shared with another player. `nil` when
    /// every player has an exclusive seat. Surfaced by `GameTableView`.
    var sharedSeatPlayerCount: Int?
    /// The game master's local menu selection. Highlighting is intentionally
    /// not represented here because multiple shared pins may be highlighted.
    var selectedPinId: UUID?
    var selectedPin: MapPinModel?
    /// Where each popover (pin menu, pin photo, map photo) stands as a RealityKit attachment,
    /// on visionOS. See `GameTableModel+Popovers.swift`.
    let popoverAnchors = TablePopoverAnchors()
    /// Where the control panels of the local seat stand beside its dice (visionOS). See
    /// `GameTableModel+SeatControls.swift`.
    let seatPanelAnchors = TableSeatPanelAnchors()
    /// How many dice the local seat's row holds, which pushes its control panels outward.
    var seatDiceCount = 0
    /// The control group whose panel is open above the seat's dock, if any.
    var openSeatGroup: TableSeatGroup?
    /// Whether the audio player (the game master's) or the volume slider (a player's) is open, in
    /// a seat panel of its own that the volume button of the controls toggles. It stays open when
    /// the controls group closes.
    var isVolumeOpen = false
    /// Whether the map controls are open above the map dock. Opens by itself the first time a
    /// map is shown (`openMapControlsOnFirstMap()`), after that it is the game master's.
    var isMapControlsOpen = false
    /// Whether the map controls have opened by themselves for a map yet.
    @ObservationIgnored
    var didOpenMapControlsForMap = false
    /// The set index of each die of the local seat's row, in the order they lie.
    var seatDiceSetIndices: [Int] = []
    /// Whether the dice edit mode is on: the dice bag stands over the dice and each die has its
    /// remove popover. Follows `DiceDisplayModel.isEditing`. See `GameTableModel+DiceEditing.swift`.
    var isDiceEditing = false
    /// The dice bag popover, and one remove popover per die of the row.
    let diceBagAnchor = TablePopoverAnchor(name: "DiceBagAnchor")
    let diceRemoveAnchors = (0 ..< GameTableModel.maxRemovePopovers).map { TablePopoverAnchor(name: "DiceRemoveAnchor\($0)") }
    /// The table scale the panels cancel (`GameRenderer.applyScale`).
    var seatPanelTableScale: Float = 1
#if !os(visionOS)
    /// Where each open popover points: its target's frame in the table view. Recomputed every
    /// rendered frame, because the system's camera controls move the camera without telling
    /// SwiftUI.
    var popoverSources: [TablePopoverKind: TablePopoverSource] = [:]
#endif
    /// The pin whose photo popover is open on this table, and that pin's state. Local
    /// presentation state, like the pin menu selection: a double tap opens it on this device
    /// only, the game master's shared flag (`isPhotoShared`) opens it on every device.
    var photoPinId: UUID?
    var photoPin: MapPinModel?
    /// Pins whose photo the game master was showing at the last sync, so that only a change of
    /// the flag opens or closes the popover. See `MapPinPhotoSharing`.
    var sharedPhotoPinIds: Set<UUID> = []
    /// Where the photo the game master shows on the map points, in the pin container's space.
    /// See `GameTableModel+MapPhoto.swift`.
    var mapPhotoPosition: SIMD3<Float>?
    /// Resolved once per drag gesture by `pinDragChanged(pinId:position:)` and cleared by
    /// `pinDragEnded(pinId:position:)`, so the per-tick drag path doesn't re-scan `pinPawns`.
    var cachedDragPawn: (pinId: UUID, pawn: PinPawn)?
    var currentPhotoId: UUID?
    var currentPhotoVersion: Int?
    /// The photo each pin is currently loading a thumbnail for.
    var pendingPinPhotoIds: [UUID: UUID] = [:]
    /// Names the load behind `pendingPinPhotoIds[pinId]`, so a finished load clears only its own
    /// bookkeeping. See CODE_AUDIT_26 §3.5.
    var pendingPinLoadTokens: [UUID: UUID] = [:]
    /// The photo, and the state of its item, whose thumbnail load last failed for a pin. Not retried
    /// until the pin's photo or that item's state changes (e.g. the file reaches a player later).
    var failedPinPhotos: [UUID: PinPhotoLoadAttempt] = [:]
    /// One observation watcher per pin whose photo failed to load; re-syncs the pins once the
    /// photo item changes so the load is retried without a mode switch.
    var pinPhotoRetryTasks: [UUID: Task<Void, Never>] = [:]
    /// The figures the party's standard shows, and the task that draws their photos into it.
    var shownPartyFigures: PartyFiguresKey?
    var partyFiguresTask: Task<Void, Never>?
    /// Off while the viewer reduces motion, see `setAnimatesPartyPin(_:)`.
    var animatesPartyPin = true
    /// Tracks the `Task` spawned per pin by `syncPawnsWithMapPins()` so a pin whose photo load is
    /// superseded (or the whole model torn down) can have its in-flight load cancelled.
    var pendingThumbnailTasks: [UUID: Task<Void?, Never>] = [:]
    /// Tracks the in-flight `updateFogOfWar` `Task`, created and replaced only through
    /// `replaceFogOfWarTask(isGameMaster:)` so every fog-affecting entry point — `displayMode`'s
    /// `didSet`, room toggle/focus, "show/hide all", a map change, a remote map update — shares one
    /// cancel-then-replace point instead of racing each other.
    var fogOfWarTask: Task<Void, Never>?
    /// Tracks the in-flight `performMapChange` `Task`, created and replaced only through
    /// `replaceMapChangeTask(isGameMaster:)`. The view's initial-appear `.task` and its
    /// `.task(id:)` map-selection watcher are independent Task hierarchies on this model, so
    /// SwiftUI's automatic cancel-on-id-change only protects re-entrant calls within one of them;
    /// this choke point protects across both.
    var mapChangeTask: Task<Void, Never>?
    /// Reads a map photo (the picture and its rotation) in place of the photo root; a test holds a load back with it.
    @ObservationIgnored var mapPhotoLoader: (@MainActor (UUID) async -> (AKImage, Double)?)?
    /// The number of content updates (`sendMapContent(for:force:)`, ordered on the map root's
    /// shared chain) still pending per map. While one is pending for a map, plain state
    /// broadcasts for it are left to the chain, which ends with a live map state, so they can no
    /// longer overtake the content update. See CODE_AUDIT_19 §3.12.
    @ObservationIgnored
    var pendingMapContentBroadcasts: [UUID: Int] = [:]
    /// Signature of every value that affects the rendered board texture.
    /// Pin-only mapState messages can then skip a full fog recomposite.
    var fogSignature: Int?
    /// Bumped whenever a board render starts or the board is cleared, so a slow off-main render
    /// that a newer request has superseded is discarded instead of applied.
    var boardRenderGeneration = 0

    init(mapRoot: MapRootModel, photoRoot: PhotoRootModel) {
        self.mapRoot = mapRoot
        self.photoRoot = photoRoot

        renderer = TableGameRenderer()
        setup = TableGameSetup(root: renderer.root)

#if os(visionOS)
        tabletopGame = TabletopGame(tableSetup: setup.setup)
        observer = GameObserver(tabletop: tabletopGame, renderer: renderer)
        tabletopGame.addObserver(observer)
        tabletopGame.addRenderDelegate(renderer)
#endif

        renderer.game = self
        attachWeather()
        resetGame()
    }

    isolated deinit {
        pendingThumbnailTasks.values.forEach { $0.cancel() }
        pinPhotoRetryTasks.values.forEach { $0.cancel() }
        partyFiguresTask?.cancel()
        fogOfWarTask?.cancel()
        mapChangeTask?.cancel()
#if os(visionOS)
        tabletopGame.removeObserver(observer)
        tabletopGame.removeRenderDelegate(renderer)
#endif
    }
}

#if os(visionOS)
/// A set of dice on the table with a result popover of its own.
enum TableDiceGroup: Hashable {
    /// A seat's own dice.
    case seat(TableSeatIdentifier)
    /// The dice of one guest at the guest seat: an index into `GameTableModel.guestGroups`.
    case guest(Int)
}
#endif

extension Logger {
    static let gameTable = Logger(subsystem: subsystem, category: "GameTable")
}

#endif
