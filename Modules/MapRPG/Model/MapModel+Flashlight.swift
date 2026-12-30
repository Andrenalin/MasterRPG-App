// @copyright André Trettin

import CoreGraphics
import Foundation

public extension MapModel {
    var isFlashlightOn: Bool { flashlight?.isOn == true }

    /// Whether the game master sees the hex cells clear or shaded instead of green: on a landscape, and in the flashlight
    /// mode, where the players' lights reveal the cells.
    var hasShadedHexCells: Bool { terrain != nil || isFlashlightOn }

    /// Switches the flashlight mode. What was seen stays for the next time it is on.
    func setFlashlight(_ isOn: Bool) {
        guard isOn != isFlashlightOn else { return }
        var value = flashlight ?? MapFlashlight()
        value.isOn = isOn
        flashlight = value
    }

    /// What the lights of the map reach right now.
    var lighting: MapLighting {
        MapLighting(entries: entries, walls: walls, pins: mapPins, canvas: CGSize(width: width, height: height), pixelsPerMeter: pixelsPerMeter)
    }
}

extension MapModel {
    /// Remembers what the players' lights pass over: on a hex map the open cells are revealed for good, elsewhere the ground
    /// is noted in the flashlight's memory. Called whenever pins or entries change, on every device alike; it changes nothing
    /// that is already known.
    func exploreByLight() {
        guard !isExploring, var memory = flashlight, memory.isOn else { return }
        isExploring = true
        defer { isExploring = false }
        let lighting = lighting
        if lighting.isHexMap {
            let opened = Set(lighting.openCells.filter { !$0.isShown }.map(\.id))
            guard !opened.isEmpty else { return }
            var updated = entries
            // As a cell revealed by hand: the hidden rooms on it are shown too.
            for cellId in opened { Self.toggle(cellId, in: &updated) }
            entries = updated
        } else {
            let canvas = CGSize(width: width, height: height)
            let sight = lighting.sightOutlines()
            for source in lighting.sources where source.isRemembered {
                memory.explore(lighting.outline(of: source), canvas: canvas, sight: source.needsSight ? sight : nil)
            }
            if memory != flashlight { flashlight = memory }
        }
    }
}
