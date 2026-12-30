// @copyright André Trettin

#if os(iOS) || os(macOS) || os(visionOS)
import CoreGraphics
import Foundation
import MapRPG
import RealityKit

/// The popovers the table shows over a pin or a point of the map.
enum TablePopoverKind: CaseIterable, Hashable, Sendable {
    /// The game master's pin action menu.
    case pinMenu
    /// A pin's photo.
    case pinPhoto
    /// The photo the game master shows on the map.
    case mapPhoto

    /// The attachment's id in the visionOS volume.
    var attachmentId: String {
        switch self {
        case .pinMenu: "pin-menu"
        case .pinPhoto: "pin-photo"
        case .mapPhoto: "map-photo"
        }
    }

    fileprivate var anchorName: String {
        switch self {
        case .pinMenu: "PinMenuAnchor"
        case .pinPhoto: "PinPhotoAnchor"
        case .mapPhoto: "MapPhotoAnchor"
        }
    }
}

/// One anchor per popover kind: where it stands as a RealityKit attachment, on visionOS.
@MainActor
struct TablePopoverAnchors {
    private let pinMenu = TablePopoverAnchor(name: TablePopoverKind.pinMenu.anchorName)
    private let pinPhoto = TablePopoverAnchor(name: TablePopoverKind.pinPhoto.anchorName)
    private let mapPhoto = TablePopoverAnchor(name: TablePopoverKind.mapPhoto.anchorName)

    subscript(kind: TablePopoverKind) -> TablePopoverAnchor {
        switch kind {
        case .pinMenu: pinMenu
        case .pinPhoto: pinPhoto
        case .mapPhoto: mapPhoto
        }
    }
}

extension GameTableModel {
    // MARK: - Popover attachments (visionOS)

    /// Registers the SwiftUI attachment used for a popover. See `TablePopoverAnchor` for how it
    /// stands on the table and why a stale attachment is discarded first.
    func registerAttachment(_ attachment: Entity, for kind: TablePopoverKind) {
        popoverAnchors[kind].register(attachment, in: renderer.root)
        updateAttachmentPosition(for: kind)
    }

    /// The attachment view reports its own height, in meters, whenever its layout changes.
    func attachmentHeightChanged(_ height: Float, for kind: TablePopoverKind) {
        popoverAnchors[kind].attachmentHeightChanged(height)
    }

    /// Detaches every popover attachment from the persisted table root before its owning
    /// `RealityView`/window tears down. See `TablePopoverAnchor.detach()`.
    func detachAttachments() {
        for kind in TablePopoverKind.allCases {
            popoverAnchors[kind].detach()
        }
    }

    func updateAttachmentPositions() {
        for kind in TablePopoverKind.allCases {
            updateAttachmentPosition(for: kind)
        }
    }

    /// Stands the popover's anchor on its target, or hides it when it has none.
    func updateAttachmentPosition(for kind: TablePopoverKind, cachedPawn: PinPawn? = nil) {
        guard let tip = popoverArrowTip(for: kind, cachedPawn: cachedPawn) else {
            popoverAnchors[kind].hide()
            return
        }
        popoverAnchors[kind].show(at: tip)
    }

    /// How far above a pin's base the popover's arrow ends at least: just clear of a flat token.
    static let pinMenuArrowTipHeight: Float = 0.03
    /// The gap between the top of a pin's standee and the popover's arrow tip.
    static let pinPopoverClearance: Float = 0.01

    /// The arrow tip above a pawn: clear of its standee's head when the photo stands upright.
    static func pinPopoverArrowTipHeight(pawnTopHeight: Float) -> Float {
        max(pinMenuArrowTipHeight, pawnTopHeight + pinPopoverClearance)
    }

    /// The pin a popover of `kind` is open on, `nil` for one that is not open or belongs to no
    /// pin.
    func popoverPinId(for kind: TablePopoverKind) -> UUID? {
        switch kind {
        case .pinMenu:
            selectedPin != nil && showsMasterTools ? selectedPinId : nil
        case .pinPhoto:
            photoPin != nil ? photoPinId : nil
        case .mapPhoto:
            nil
        }
    }

    private func popoverArrowTip(for kind: TablePopoverKind, cachedPawn: PinPawn?) -> SIMD3<Float>? {
        if kind == .mapPhoto {
            return mapPhotoPosition.map { $0 + SIMD3<Float>(0, Self.pinMenuArrowTipHeight, 0) }
        }
        guard let pinId = popoverPinId(for: kind),
              let pawn = cachedPawn ?? setup.pinPawns.first(where: { $0.pinId == pinId }) else { return nil }
        let tipHeight = Self.pinPopoverArrowTipHeight(pawnTopHeight: pawn.topHeight)
        return pawn.entity.position + SIMD3<Float>(0, tipHeight, 0)
    }

#if !os(visionOS)
    // MARK: - Popover sources (camera-based table)

    /// Projects every open popover's target into the table view. Runs every rendered frame;
    /// `project` maps a scene position to the table view's coordinate space.
    func updatePopoverSources(project: (SIMD3<Float>) -> CGPoint?) {
        for kind in TablePopoverKind.allCases {
            setPopoverSource(popoverSource(for: kind, project: project), for: kind)
        }
    }

    private func popoverSource(for kind: TablePopoverKind, project: (SIMD3<Float>) -> CGPoint?) -> TablePopoverSource? {
        if kind == .mapPhoto {
            guard let photo = mapPhoto,
                  let position = mapPhotoPosition,
                  let point = project(setup.pinContainer.convert(position: position, to: nil)),
                  let frame = MapPhotoPopoverSource.rectangle(atViewportPoint: point)
            else { return nil }
            return TablePopoverSource(id: photo.itemId, frame: frame)
        }
        guard let pinId = popoverPinId(for: kind),
              let pawn = setup.pinPawns.first(where: { $0.pinId == pinId }) else { return nil }
        let bounds = pawn.entity.visualBounds(relativeTo: nil)
        let corners = TablePopoverSource.corners(min: bounds.min, max: bounds.max)
        return TablePopoverSource.frame(enclosing: corners.map(project)).map {
            TablePopoverSource(id: pinId, frame: $0)
        }
    }

    /// Publishes only a visible change: the source is recomputed every rendered frame.
    private func setPopoverSource(_ source: TablePopoverSource?, for kind: TablePopoverKind) {
        guard let source else {
            clearPopoverSource(for: kind)
            return
        }
        if source.differsVisibly(from: popoverSources[kind]) {
            popoverSources[kind] = source
        }
    }

    func clearPopoverSource(for kind: TablePopoverKind) {
        if popoverSources[kind] != nil {
            popoverSources[kind] = nil
        }
    }
#endif
}
#endif
