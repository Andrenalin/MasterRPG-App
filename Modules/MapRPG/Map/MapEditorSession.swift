// @copyright André Trettin

import CoreRPG
import SwiftUI

// Renamed from MapEditorModel.swift (the file's only type was MapEditorSession,
// not MapEditorModel) and split — see CODE_AUDIT §9.13:
// - MapEditorSession+Toolbar.swift: toolbar-scale reshare tracking
// - MapEditorSession+Content.swift: pins/entries sync, change/appear lifecycle
// - MapEditorSession+Viewport.swift: container size, zoom, viewport-fit
// - MapCanvasGeometryResolver.swift: standalone, no dependency on this type
//
// The `Dependencies` properties below are internal rather than `private` so
// the extensions above (in their own files) can reach them — Swift's
// `private` only extends to same-file extensions.

@MainActor @Observable
final class MapEditorSession {
    // MARK: - View State

    let configuration: MapEditorConfiguration
    let actions: MapEditorActions
    let viewport: ViewportModel
    var pins: MapPinViewModel
    let rooms: MapRoomStore
    let selection = MapEditorSelectionStore()
    var entries: MapEntryViewerModel { rooms.passive }
    var editEntries: MapEntryViewerModel { rooms.active }
    var focusId: MapEntryModel.ID?
    /// The last pinch or zoom command of the user, for what a zoom leads to: the map of a frame, or back.
    private(set) var zoomEvent: MapZoomEvent?
    /// How far the map zooms, as a multiple of the zoom that fits; small frames need more than the usual.
    private(set) var maximumZoom: CGFloat = 8
    /// How many map tiles the map has, for the editor's header.
    var tileCount = 0
    /// Where the finger or pointer is down on the canvas, in the view's points; a long press reads it.
    @ObservationIgnored var pressLocation: CGPoint?
    /// The size of the name of each map tile that is shown, so that a tap on a name is found.
    @ObservationIgnored var tileLabelSizes: [UUID: CGSize] = [:]
    /// The walls, doors and windows of the map. They are no rooms, so the room stores never hold them;
    /// the structure layer draws them with their textures.
    private(set) var structures: [MapEntryModel] = []
    /// The walls like the one just drawn that `+` adds next; see `MapEditController+Walls.swift`.
    let wallSuggestions = MapWallSuggestionModel()
    /// The sheet and progress of "Generate Room"; see `MapEditController+GenerateRoom.swift`.
    let roomGeneration = MapRoomGenerationModel()
    /// The guide that leads a user through detecting the rooms of a photo map; see `MapEditController+Onboarding.swift`.
    let roomOnboarding = MapRoomOnboardingModel()
    /// What the editor edits: `.room` (the default), `.wall`, `.door` or `.window`. The header counts the entries of this
    /// type and Previous and Next walk through them; the one being edited gets needles like a room. Set with
    /// `setDrawingType(_:)`.
    private(set) var drawingType: MapRoomType = .room
    /// The piece a tap places while furniture is drawn, picked in the catalog.
    var furnitureKind: MapFurnitureKind = .table
    /// The period picked in the catalog; `nil` until one is, and the map's furniture says which.
    var furniturePeriod: MapPeriod?

    /// The type whose entries the editor colours: the one being drawn, while the map is edited. The other types are grey. `nil`
    /// outside the editing, where every type keeps its colour.
    var highlightedType: MapRoomType? {
        mapMode == .edit && displayMode != .player && !configuration.isTileEditor ? drawingType : nil
    }
    /// The walls or doors that are picked together, the ones along a room: the toolbar's menu then acts on all of them at once.
    /// Empty when no group is picked. The next tap on the map, or another type, ends it.
    private(set) var selectedStructureIds: [UUID] = []
    /// The walls, doors or windows the photo picker is up for. Kept apart from the edited entry so a tap on the map that
    /// clears the selections cannot lose them while the picker is open.
    var textureStructureIds: [UUID] = []
    /// Whether the photo picker for the texture of `textureStructureId` is up.
    var isTextureSelectionPresented = false
    /// The playable video of an animated map, `nil` for a still map and while the video file is
    /// not on this device: the canvas shows the poster image meanwhile.
    var video: PhotoVideoSource?
    var appeared = false
    /// The view's Reduce Motion setting, for the animations the session and the edit controller
    /// start outside a view. See CODE_AUDIT_31 §8.3.
    var reduceMotion = false

    /// `animation`, or none with Reduce Motion on.
    func motion(_ animation: Animation) -> Animation? {
        animation.reduced(if: reduceMotion)
    }
    var mapId: UUID

    // Working copy of MapModel — owned here, mutated by MapEditController
    var workingCopy: MapModel?
    /// The stored map as the editor last saw it: when it opened, after its own commit and after taking a change from
    /// elsewhere. What differs from it was changed elsewhere (`MapExternalChange`).
    var externalBaseline: MapModel?
    /// The map as the editor opened it, with what was changed elsewhere since. Cancel writes its editor-owned fields back.
    /// See CODE_AUDIT_31 §5.22.
    var mapAtOpen: MapModel?
    let history: MapEditorHistory

    // MARK: - Toolbar State (merged from EditToolBarModel)

    var pinScale: CGFloat
    var hexScale: Double
    /// Counts the releases of the game toolbar's hex-scale slider; `MapEditor` rebuilds the grid
    /// when it changes. See CODE_AUDIT_21 §5.19.
    var hexScaleCommit = 0
    // Max room coordinate extent relative to the map image; 1.0 is the image boundary.
    var maxWidthRatio: Double = 1.0
    var maxHeightRatio: Double = 1.0
    // Set alongside maxWidthRatio/maxHeightRatio (which clamp at 1.0 and so can't
    // represent overflow by themselves) whenever a room coordinate actually falls
    // outside the map's stored width/height — see EditController.isMapSizeOutOfSync.
    var isMapSizeOutOfSync: Bool = false
    var lastPinScale: CGFloat = 1
    var lastHexScale: Double = 1
    var lastIsHexMap: Bool = false
    var isHexMap: Bool = false
    var displayMode: MapDisplayMode = .master
    /// Set when the room editor's toolbar switches the display mode; cleared by its overlay.
    var displayModeAnnouncement: MapDisplayModeAnnouncement?
    var hideCloseButton: Bool = false
    /// Whether the editor shows its working copy on the 3D table instead of the 2D canvas. The
    /// table acts on the same working copy through `tableLink`. See `MapEditController.toggleTablePreview`.
    var isTablePreview = false
    /// The connection between this editor and its 3D table (the view on iOS and macOS, the
    /// window on visionOS): the table reads the working copy and acts on it through it, and
    /// every recorded edit tells it to draw again.
    let tableLink = MapTablePreviewLink()
    /// Whether a read-only 3D view covers the canvas, so the edit tools wait.
    var isCanvasCovered: Bool { isTablePreview }

    // MARK: - Game Mode State

    var mapMode: MapMode { configuration.mode }
    var playerPinId: UUID? { configuration.playerPinId }
    /// The game toolbar's "Share Map" state, kept in the map root's `RootModel.isMapStreaming`
    /// once `MapEditor` attaches it, so the 2D map and the 3D table always agree.
    /// `localIsStreaming` only covers a session that has no root attached (yet).
    var isStreaming: Bool {
        get { sharedRootModel?.isMapStreaming ?? localIsStreaming }
        set {
            if let sharedRootModel {
                sharedRootModel.isMapStreaming = newValue
            } else {
                localIsStreaming = newValue
            }
        }
    }
    /// Weak: `RootModel.gameEditorModel` retains the game session.
    @ObservationIgnored weak var sharedRootModel: RootModel?
    /// The map root of a game session, which knows the map's scanned building. Weak, like `sharedRootModel`.
    @ObservationIgnored weak var mapRootModel: MapRootModel?
    private var localIsStreaming = true
    var isPointing: Bool = false
    /// Apple Pencil room drawing (edit mode, iOS): the pencil draws a room outline while fingers
    /// keep panning and zooming. See `MapEditorSession+Pencil.swift`.
    var isPencilDrawing = false
    /// The outline being drawn, sampled in map (content) coordinates.
    var pencilStroke = MapPencilStroke()
    /// Where the stroke being drawn landed (viewport coordinates); tells a new stroke from the
    /// next sample of the current one, so a cancelled stroke cannot leak into the next.
    @ObservationIgnored var pencilStrokeOrigin: CGPoint?
    /// A pencil stroke is being drawn. The finger viewport gestures are off meanwhile: they would move
    /// the displayed transform under the stroke, which samples with the committed one.
    /// See CODE_AUDIT_26 §5.92.
    var isPencilStrokeActive: Bool {
        isPencilDrawing && !pencilStroke.points.isEmpty
    }

    var isPointerInteractionActive: Bool {
        mapMode == .gameMaster && isPointing
    }

    var roomHitTargetsAreEnabled: Bool {
        // A Solo Game shows the players' view (`.player`) on the host's screen, and the door and room taps are the host's.
        guard displayMode == .master || actions.coMaster != nil, !isPointerInteractionActive, !isPencilDrawing else { return false }
        return switch mapMode {
        case .edit:
            // Furniture is placed inside rooms: their targets would take the tap.
            editEntries.entries.isEmpty && drawingType != .furniture
        case .gameMaster:
            true
        case .player, .viewer:
            false
        }
    }

    /// Whether taps reach the lights: the game master's, the Solo Game host's and a player's (see `switchableLights`).
    /// Whether a tap opens and closes the doors, which are highlighted while it does.
    var doorHitTargetsAreEnabled: Bool { mapMode == .gameMaster && roomHitTargetsAreEnabled }

    var lightHitTargetsAreEnabled: Bool {
        switch mapMode {
        case .gameMaster: roomHitTargetsAreEnabled
        case .player: !isPointerInteractionActive && !isPencilDrawing
        case .edit, .viewer: false
        }
    }

    var iconDisplayMode: String {
        Self.icon(for: displayMode)
    }

    static func icon(for mode: MapDisplayMode) -> String {
        switch mode {
        case .master: "rectangle.3.offgrid.fill"
        case .player: "rectangle.lefthalf.inset.filled"
        case .reader: "rectangle.3.offgrid"
        }
    }

    /// Room outlines (points, needles, pencil strokes) are edited in the editor's game master
    /// and viewer display modes only. The player display mode previews what players see, so it
    /// is read-only.
    var canEditRoomOutline: Bool {
        mapMode == .edit && displayMode != .player
    }

    func toggleDisplayMode() {
        let next: MapDisplayMode = switch displayMode {
        case .master: .player
        case .player: .reader
        case .reader: .master
        }
        setDisplayMode(next)
    }

    /// Chooses the display mode, as the display mode menu does.
    func setDisplayMode(_ mode: MapDisplayMode) {
        guard mode != displayMode else { return }
        displayMode = mode
        if mapMode == .edit {
            displayModeAnnouncement = MapDisplayModeAnnouncement(mode: displayMode)
        }
        if !canEditRoomOutline {
            // The pencil toggle leaves the toolbar with the mode; it must not stay armed.
            setPencilDrawing(false)
        }
    }

    // MARK: - Dependencies

    var image: AKImage
    var photoDegrees: Double
    var canvasSize: CGSize
    var measuredContainerSize: CGSize
    var containerSize: CGSize
    var trailingViewportReservation: CGFloat = 0
    var bottomViewportReservation: CGFloat = 0
    var pendingInitialFitMapId: UUID?
    var awaitingInitialRoomHydration = false
    var presentationIsActive = false
    @ObservationIgnored private var actionRouter: MapEditorActionRouter?

    /// Keeps a zoom of the user. A drag that only moves the map is none.
    func recordZoom(_ magnification: CGFloat, from baseline: ViewportTransform) {
        guard abs(magnification - 1) > 0.02 else { return }
        zoomEvent = MapZoomEvent(magnification: magnification, wasAtFit: viewport.geometry.isAtFit(baseline, tolerance: 0.02))
    }

    /// Zooms about the middle of the view, for menu and keyboard commands.
    func zoom(by factor: CGFloat) {
        let baseline = viewport.transform
        viewport.zoom(by: factor)
        recordZoom(factor, from: baseline)
    }

    func updateMaximumZoom(_ zoom: CGFloat) {
        guard maximumZoom != zoom else { return }
        maximumZoom = zoom
        viewport.resize(to: makeViewportConfiguration())
    }

    // MARK: - Initialization

    init(
        map: MapModel,
        image: AKImage,
        photoDegrees: Double,
        containerSize: CGSize = .zero,
        configuration: MapEditorConfiguration,
        actions: MapEditorActions = MapEditorActions(),
        trailingViewportReservation: CGFloat = 0,
        bottomViewportReservation: CGFloat = 0
    ) {
        self.configuration = configuration
        self.actions = actions
        self.image = image
        self.photoDegrees = photoDegrees
        let resolvedCanvasSize = Self.canvasSize(map: map, image: image, degrees: photoDegrees)
        let normalizedTrailingReservation = trailingViewportReservation.isFinite
            ? max(0, trailingViewportReservation)
            : 0
        let normalizedBottomReservation = bottomViewportReservation.isFinite
            ? max(0, bottomViewportReservation)
            : 0
        let effectiveContainerSize = Self.effectiveContainerSize(
            measuredSize: containerSize,
            trailingReservation: normalizedTrailingReservation,
            bottomReservation: normalizedBottomReservation
        )
        self.canvasSize = resolvedCanvasSize
        self.measuredContainerSize = containerSize
        self.containerSize = effectiveContainerSize
        self.trailingViewportReservation = normalizedTrailingReservation
        self.bottomViewportReservation = normalizedBottomReservation
        self.pinScale = map.pinScale
        self.hexScale = map.hexMapScale
        self.lastPinScale = map.pinScale
        self.lastHexScale = map.hexMapScale
        self.isHexMap = map.entries.contains(where: { $0.isHexGrid })
        self.lastIsHexMap = map.entries.contains(where: { $0.isHexGrid })
        self.displayMode = configuration.displayMode
        self.mapId = map.id
        self.history = MapEditorHistory(map: map)
        self.pendingInitialFitMapId = effectiveContainerSize.isFiniteAndPositive
            && resolvedCanvasSize.isFiniteAndPositive
            ? nil
            : map.id

        let viewportConfiguration = ViewportConfiguration(
            id: map.id,
            contentSize: resolvedCanvasSize,
            containerSize: effectiveContainerSize,
            maximumScaleMultiplier: 8,
            panPolicy: .minimumVisible(44)
        )
        let viewportModel = ViewportModel(configuration: viewportConfiguration)
        self.viewport = viewportModel
        // Placed like every later reset: unplaced (`.zero`) pins were drawn at the top-left
        // corner until the next change. See CODE_AUDIT_31 §5.21.
        self.pins = MapPinViewModel(
            mapPins: MapPinPlacement.displayPins(map.mapPins, in: map, pinScale: map.pinScale),
            pointer: map.pointer
        )
        // Game mode seeds entries immediately (no working-copy merge needed); edit mode
        // starts empty and lets firstAppear/resetEntries do the merge against the working copy.
        self.rooms = MapRoomStore(
            mapId: map.id,
            passiveEntries: configuration.mode == .edit ? [] : map.entries
        )

        pins.configureInteractionHandler { [weak self] event in
            self?.handlePinSelection(event)
        }
        rooms.active.configureNeedleSelectionHandler { [weak self] point in
            self?.handleNeedleSelection(point)
        }
    }

    convenience init(
        map: MapModel,
        image: AKImage,
        photoDegrees: Double,
        containerSize: CGSize,
        displayMode: MapDisplayMode = .master,
        mapMode: MapMode = .edit,
        playerPinId: UUID? = nil
    ) {
        self.init(
            map: map,
            image: image,
            photoDegrees: photoDegrees,
            containerSize: containerSize,
            configuration: MapEditorConfiguration(
                mode: mapMode,
                displayMode: displayMode,
                playerPinId: playerPinId
            )
        )
    }

    private func handlePinSelection(_ event: MapPinInteractionEvent) {
        switch event {
        case let .tap(pin, _):
            rooms.active.selectNeedle(nil)
            selection.selectPin(pins.isExpandedId == pin.id ? pin.id : nil)
        case let .longPress(pin, _):
            rooms.active.selectNeedle(nil)
            selection.selectPin(pins.isExpandedId == pin.id ? pin.id : nil)
        case .doubleTap:
            rooms.active.selectNeedle(nil)
            selection.selectPin(nil)
        case .beginMove:
            rooms.active.selectNeedle(nil)
            selection.selectPin(nil)
        case .action(.copy, _, _, _):
            // The duplicate took over the expanded action menu.
            selection.selectPin(pins.isExpandedId)
        case .move, .action, .setting:
            break
        }
        actionRouter?.handle(.pin(event))
    }

    private func handleNeedleSelection(_ point: MapNeedlePointModel?) {
        selection.selectNeedle(point?.id)
        if point != nil {
            pins.isExpandedId = nil
        }
    }

    func beginNeedleDrag(_ point: MapNeedlePointModel) {
        pins.isExpandedId = nil
        editEntries.selectNeedle(point)
        selection.selectNeedle(point.id)
    }

    func installActionRouter(_ router: MapEditorActionRouter?) {
        actionRouter = router
    }

    func route(_ event: MapEditorEvent) {
        actionRouter?.handle(event)
    }

    /// The types the editor can draw, in the order of the toolbar menu.
    static let drawingTypes: [MapRoomType] = [.room, .tile, .wall, .door, .window, .furniture, .fill, .cover]

    /// Switches the type the editor edits. The entry being edited is the caller's to end
    /// (`MapEditController.changeDrawingType`), as it is of the old type.
    func setDrawingType(_ type: MapRoomType) {
        guard Self.drawingTypes.contains(type), type != drawingType else { return }
        drawingType = type
        clearSelections()
        // The pencil toggle leaves the toolbar with a type it cannot draw.
        if !canDrawWithPencil { setPencilDrawing(false) }
    }

    /// Opens the photo picker for the texture of a wall, door or window.
    func beginTextureSelection(for entryId: UUID) {
        beginTextureSelection(forAll: [entryId])
    }

    /// Opens the photo picker for the texture of several walls, doors or windows at once.
    func beginTextureSelection(forAll entryIds: [UUID]) {
        textureStructureIds = entryIds
        isTextureSelectionPresented = true
    }

    /// Picks `entryIds` together, replacing an earlier group.
    func selectStructures(_ entryIds: [UUID]) {
        selectedStructureIds = entryIds
    }

    /// Takes the walls, doors, windows and fills out of `entries`, the entries a map change brings: the ones the editor draws as
    /// outlines over the picture.
    func updateStructures(from entries: [MapEntryModel]) {
        let updated = entries.filter { $0.isStructure || $0.isFill }
        if updated != structures { structures = updated }
    }

    /// The pending wall, door or window (found by `+`, dashed blue) at a point of the viewport, `nil` when there is none, or
    /// when the editor does not show them: only while it draws their type in edit mode.
    func pendingWallId(atViewport location: CGPoint) -> UUID? {
        guard mapMode == .edit, displayMode != .player, !configuration.isTileEditor,
              !wallSuggestions.pending(for: drawingType).isEmpty else { return nil }
        let scale = max(viewport.transform.scale, 0.0001)
        return wallSuggestions.pendingWallId(
            at: contentPoint(fromViewport: location),
            tolerance: MapEditController.structureTapSlop / scale
        )
    }

    func clearSelections() {
        if !selectedStructureIds.isEmpty { selectedStructureIds = [] }
        wallSuggestions.clearSelection()
        selection.clear()
        pins.isExpandedId = nil
        // Content changes land here too: the local popover closes, nothing is unshared.
        pins.setPhotoPinId(nil)
        editEntries.selectNeedle(nil)
    }
}

/// A pinch or zoom command of the user.
struct MapZoomEvent: Equatable {
    var id = UUID()
    /// Above 1 zooms in.
    var magnification: CGFloat
    /// Whether the whole map was shown before it.
    var wasAtFit: Bool
}
