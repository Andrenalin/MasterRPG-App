// @copyright André Trettin

import CoreRPG
import Foundation

/// What another place changed in a map since the map editor last looked at it: the inspector, the entry editor, a running
/// game or another device. The editor takes it into its working copy, into the map it opened and into its undo steps, so
/// that committing, Cancel and Undo touch only what the editor itself changed. See CODE_AUDIT_32 §5.3, §5.4, §5.17, §5.18.
@MainActor
struct MapExternalChange {
    /// The elements of a list that came, went or differ.
    private struct Changes<Element: Identifiable & Equatable> where Element.ID == UUID {
        var added: [Element]
        var removed: Set<UUID>
        var changed: [UUID: (old: Element, new: Element)]

        init(from old: [Element], to new: [Element]) {
            let oldById = Dictionary(old.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
            let newIds = Set(new.map(\.id))
            added = new.filter { oldById[$0.id] == nil }
            removed = Set(oldById.keys).subtracting(newIds)
            changed = [:]
            for element in new {
                if let before = oldById[element.id], before != element {
                    changed[element.id] = (before, element)
                }
            }
        }

        var isEmpty: Bool { added.isEmpty && removed.isEmpty && changed.isEmpty }

        /// `list` with these changes. An element of `keeping` is not removed, and what the list no longer holds is not
        /// brought back by a change to it: it was deleted in the editor.
        func applied(to list: [Element], keeping: UUID?, changing: (Element, _ old: Element, _ new: Element) -> Element) -> [Element] {
            var result = list.filter { $0.id == keeping || !removed.contains($0.id) }
            for index in result.indices {
                if let change = changed[result[index].id] {
                    result[index] = changing(result[index], change.old, change.new)
                }
            }
            let held = Set(result.map(\.id))
            result += added.filter { !held.contains($0.id) }
            return result
        }
    }

    private let entries: Changes<MapEntryModel>
    private let pins: Changes<MapPinModel>
    private let displayConfig: (old: DisplayConfigModel, new: DisplayConfigModel)
    private let pinScale: CGFloat?
    private let hexMapScale: Double?
    private let pixelsPerMeter: Double?

    init(from baseline: MapModel, to current: MapModel) {
        entries = Changes(from: baseline.entries, to: current.entries)
        pins = Changes(from: baseline.mapPins, to: current.mapPins)
        displayConfig = (baseline.displayConfig, current.displayConfig)
        pinScale = baseline.pinScale == current.pinScale ? nil : current.pinScale
        hexMapScale = baseline.hexMapScale == current.hexMapScale ? nil : current.hexMapScale
        pixelsPerMeter = baseline.pixelsPerMeter == current.pixelsPerMeter ? nil : current.pixelsPerMeter
    }

    var isEmpty: Bool {
        entries.isEmpty && pins.isEmpty && displayConfig.old == displayConfig.new
            && pinScale == nil && hexMapScale == nil && pixelsPerMeter == nil
    }

    /// - Parameter activeEntryId: the entry being edited, which is not removed under the user's hand.
    func apply(to map: MapModel, keeping activeEntryId: UUID? = nil) {
        if !entries.isEmpty {
            map.entries = entries.applied(to: map.entries, keeping: activeEntryId) { entry, old, new in
                entry.applying(changesFrom: old, to: new)
            }
        }
        if !pins.isEmpty {
            // A pin changed elsewhere is taken whole.
            map.mapPins = pins.applied(to: map.mapPins, keeping: nil) { _, _, new in new }
        }
        applyDisplayConfig(to: map)
        if let pinScale { map.pinScale = pinScale }
        if let hexMapScale { map.hexMapScale = hexMapScale }
        if let pixelsPerMeter { map.pixelsPerMeter = pixelsPerMeter }
    }

    private func applyDisplayConfig(to map: MapModel) {
        let (old, new) = displayConfig
        var result = map.displayConfig
        if old.tileCoordinates != new.tileCoordinates { result.tileCoordinates = new.tileCoordinates }
        if old.color != new.color { result.color = new.color }
        if old.borderThickness != new.borderThickness { result.borderThickness = new.borderThickness }
        if old.borderColor != new.borderColor { result.borderColor = new.borderColor }
        if result != map.displayConfig { map.displayConfig = result }
    }
}
