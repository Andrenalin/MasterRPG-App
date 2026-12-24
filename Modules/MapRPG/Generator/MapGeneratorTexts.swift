// @copyright André Trettin

import Foundation

/// The offline texts: what the generator writes when no model does. Short on purpose; the writing model replaces them.
enum MapGeneratorTexts {
    /// The sentence a room is described with: what it is, how the place is kept, sometimes a detail of the place.
    static func description(of kind: MapGeneratorKind, settings: MapGeneratorSettings, random: inout MapGeneratorRandom) -> String {
        var sentences = [MapGeneratorLanguage.string(kind.profile(in: settings.period).blurb)]
        let conditionLines: [LocalizedStringResource] = switch settings.condition {
        case _ where settings.period != .fantasy:
            periodConditionLines(settings.condition)
        case .intact:
            []
        case .worn:
            [
                LocalizedStringResource("Everything here has seen heavy use.", bundle: .module),
                LocalizedStringResource("The furnishings are old and often mended.", bundle: .module)
            ]
        case .abandoned:
            [
                LocalizedStringResource("Dust and cobwebs cover everything.", bundle: .module),
                LocalizedStringResource("No one has been here for years.", bundle: .module)
            ]
        case .ruined:
            [
                LocalizedStringResource("Part of the ceiling has fallen in.", bundle: .module),
                LocalizedStringResource("Rubble and broken timber fill the corners.", bundle: .module)
            ]
        }
        if let line = random.pick(conditionLines) { sentences.append(MapGeneratorLanguage.string(line)) }

        if random.chance(0.45) {
            let details: [LocalizedStringResource] = switch settings.structure {
            case _ where settings.period != .fantasy:
                periodDetails(settings)
            case .building:
                [
                    LocalizedStringResource("The floorboards creak underfoot.", bundle: .module),
                    LocalizedStringResource("A draught stirs the air.", bundle: .module),
                    LocalizedStringResource("A faint smell of smoke hangs in the room.", bundle: .module)
                ]
            case .dungeon:
                [
                    LocalizedStringResource("The walls are cold, rough stone.", bundle: .module),
                    LocalizedStringResource("Water drips somewhere in the dark.", bundle: .module),
                    LocalizedStringResource("An old torch bracket hangs on the wall.", bundle: .module)
                ]
            case .cave:
                [
                    LocalizedStringResource("Water drips from the ceiling.", bundle: .module),
                    LocalizedStringResource("The air is damp and cold.", bundle: .module),
                    LocalizedStringResource("Something rustles high in the dark.", bundle: .module)
                ]
            }
            if let detail = random.pick(details) { sentences.append(MapGeneratorLanguage.string(detail)) }
        }
        return sentences.joined(separator: " ")
    }

    /// The small things that lie in a room, from what stands in it: one or two for each kind of furniture that holds something, no
    /// thing twice. A list in one line; empty when the furniture holds nothing.
    static func inventory(of furniture: [MapFurnitureKind], settings: MapGeneratorSettings, random: inout MapGeneratorRandom) -> String {
        var things: [String] = []
        for kind in Set(furniture).sorted(by: { $0.rawValue < $1.rawValue }) {
            var pool = settings.period == .fantasy ? contents(of: kind, settings: settings) : periodContents(of: kind, period: settings.period)
            var taken = 0
            let wanted = furniture.filter { $0 == kind }.count > 1 ? 2 : 1
            while taken < wanted, !pool.isEmpty {
                let index = random.int(0...(pool.count - 1))
                let thing = MapGeneratorLanguage.string(pool.remove(at: index))
                if !things.contains(thing) { things.append(thing) }
                taken += 1
            }
        }
        guard !things.isEmpty else { return "" }
        let list = things.joined(separator: ", ")
        return list.prefix(1).localizedUppercase + list.dropFirst()
    }

    private static func contents(of kind: MapFurnitureKind, settings: MapGeneratorSettings) -> [LocalizedStringResource] {
        let isPlain = settings.structure != .building
        switch kind {
        case .chest, .coffer, .largeChest:
            return [
                LocalizedStringResource("a handful of copper coins", bundle: .module), LocalizedStringResource("folded linen", bundle: .module),
                LocalizedStringResource("a rusty key", bundle: .module), LocalizedStringResource("a small silver ring", bundle: .module)
            ]
        case .bookcase, .shelf, .wallShelf:
            return [
                LocalizedStringResource("dusty ledgers", bundle: .module), LocalizedStringResource("a worn prayer book", bundle: .module),
                LocalizedStringResource("clay jars", bundle: .module), LocalizedStringResource("a half-burnt candle", bundle: .module)
            ]
        case .cupboard:
            return [
                LocalizedStringResource("tin plates", bundle: .module), LocalizedStringResource("a clay jug", bundle: .module),
                LocalizedStringResource("spare blankets", bundle: .module), LocalizedStringResource("a ring of keys", bundle: .module)
            ]
        case .table, .roundTable, .smallTable, .longTable, .smallRoundTable:
            return [
                LocalizedStringResource("a tallow candle", bundle: .module), LocalizedStringResource("a pewter tankard", bundle: .module),
                LocalizedStringResource("a deck of worn cards", bundle: .module), LocalizedStringResource("a folded letter", bundle: .module)
            ]
        case .counter:
            return [
                LocalizedStringResource("a set of scales", bundle: .module), LocalizedStringResource("a cash box", bundle: .module),
                LocalizedStringResource("a stack of bowls", bundle: .module)
            ]
        case .barrel, .keg, .largeBarrel:
            return [
                LocalizedStringResource("salted fish", bundle: .module), LocalizedStringResource("dark ale", bundle: .module),
                LocalizedStringResource("lamp oil", bundle: .module), LocalizedStringResource("dried peas", bundle: .module)
            ]
        case .bed:
            return [
                LocalizedStringResource("a straw mattress", bundle: .module),
                isPlain ? LocalizedStringResource("a rolled-up blanket", bundle: .module) : LocalizedStringResource("a feather pillow", bundle: .module)
            ]
        case .altar:
            return [LocalizedStringResource("a silver chalice", bundle: .module), LocalizedStringResource("burnt-out candles", bundle: .module)]
        case .sarcophagus:
            return [LocalizedStringResource("a tarnished amulet", bundle: .module), LocalizedStringResource("brittle bones", bundle: .module)]
        case .fireplace:
            return [LocalizedStringResource("cold ashes", bundle: .module), LocalizedStringResource("an iron poker", bundle: .module)]
        case .stove:
            return [LocalizedStringResource("an iron pot", bundle: .module), LocalizedStringResource("a soot-black kettle", bundle: .module)]
        case .cauldron:
            return [LocalizedStringResource("a greenish brew", bundle: .module), LocalizedStringResource("a wooden ladle", bundle: .module)]
        case .washstand:
            return [LocalizedStringResource("a cake of soap", bundle: .module), LocalizedStringResource("a cracked mirror", bundle: .module)]
        case .bathtub:
            return [LocalizedStringResource("a rough towel", bundle: .module)]
        case .throne:
            return [LocalizedStringResource("a velvet cushion", bundle: .module)]
        case .strawSack, .bunkBed:
            return [LocalizedStringResource("a straw mattress", bundle: .module), LocalizedStringResource("a rolled-up blanket", bundle: .module)]
        case .childBed:
            return [LocalizedStringResource("a patched blanket", bundle: .module), LocalizedStringResource("a wooden toy horse", bundle: .module)]
        case .doubleBed:
            return [LocalizedStringResource("a feather pillow", bundle: .module), LocalizedStringResource("a heavy quilt", bundle: .module)]
        case .canopyBed:
            return [LocalizedStringResource("a feather pillow", bundle: .module), LocalizedStringResource("a silk bed curtain", bundle: .module)]
        case .hammock:
            return [LocalizedStringResource("a frayed blanket", bundle: .module)]
        case .cradle:
            return [LocalizedStringResource("a knitted blanket", bundle: .module), LocalizedStringResource("a wooden rattle", bundle: .module)]
        case .desk:
            return [
                LocalizedStringResource("a quill and ink", bundle: .module), LocalizedStringResource("a stack of parchment", bundle: .module),
                LocalizedStringResource("a stick of sealing wax", bundle: .module), LocalizedStringResource("a folded letter", bundle: .module)
            ]
        case .workbench:
            return [
                LocalizedStringResource("a set of carving tools", bundle: .module), LocalizedStringResource("a half-finished piece of work", bundle: .module),
                LocalizedStringResource("a wooden mallet", bundle: .module)
            ]
        case .wardrobe, .dresser:
            return [
                LocalizedStringResource("folded clothes", bundle: .module), LocalizedStringResource("a heavy cloak", bundle: .module),
                LocalizedStringResource("a hairbrush", bundle: .module), LocalizedStringResource("a small jewelry box", bundle: .module)
            ]
        case .weaponRack:
            return [
                LocalizedStringResource("a rusty spear", bundle: .module), LocalizedStringResource("a notched sword", bundle: .module),
                LocalizedStringResource("a wooden shield", bundle: .module), LocalizedStringResource("a hunting bow", bundle: .module)
            ]
        case .crate:
            return [
                LocalizedStringResource("packed straw", bundle: .module), LocalizedStringResource("dried fruit", bundle: .module),
                LocalizedStringResource("iron nails", bundle: .module)
            ]
        case .chair, .stool, .armchair, .bench, .carpet, .roundCarpet, .runner, .furRug, .toilet, .step, .ladder:
            return []
        case .anvil, .forge:
            return [LocalizedStringResource("a pair of tongs", bundle: .module), LocalizedStringResource("an unfinished horseshoe", bundle: .module)]
        case .loom, .spinningWheel:
            return [LocalizedStringResource("a basket of wool", bundle: .module), LocalizedStringResource("a half-woven cloth", bundle: .module)]
        case .lectern:
            return [LocalizedStringResource("an open book", bundle: .module)]
        case .hayBale, .trough:
            return [LocalizedStringResource("a pitchfork", bundle: .module), LocalizedStringResource("a leather bridle", bundle: .module)]
        case .cage, .pillory:
            return [LocalizedStringResource("a rusty chain", bundle: .module)]
        case .armorStand:
            return [LocalizedStringResource("a dented helmet", bundle: .module), LocalizedStringResource("a chain shirt", bundle: .module)]
        case .statue, .pillar:
            return [LocalizedStringResource("a withered garland", bundle: .module), LocalizedStringResource("a name scratched into the stone", bundle: .module)]
        case .candelabrum:
            return [LocalizedStringResource("drops of cold wax", bundle: .module)]
        case .well:
            return [LocalizedStringResource("a wooden bucket", bundle: .module), LocalizedStringResource("a coil of rope", bundle: .module)]
        case .woodpile:
            return [LocalizedStringResource("a hatchet", bundle: .module)]
        case .brazier:
            return [LocalizedStringResource("glowing coals", bundle: .module)]
        case .grindstone:
            return [LocalizedStringResource("a whetstone", bundle: .module)]
        default:
            return []
        }
    }

    /// The name of the map: what the place is, and its state when it is not intact.
    static func title(settings: MapGeneratorSettings) -> String {
        let purpose = MapGeneratorLanguage.string(settings.purpose.title)
        guard settings.condition != .intact else { return purpose }
        return "\(purpose) (\(MapGeneratorLanguage.string(settings.condition.title)))"
    }

    static func summary(settings: MapGeneratorSettings, roomCount: Int, floorCount: Int) -> String {
        let purpose = MapGeneratorLanguage.string(settings.purpose.title)
        if floorCount > 1 {
            return MapGeneratorLanguage.text("\(purpose) with \(roomCount) rooms on \(floorCount) floors.")
        }
        return MapGeneratorLanguage.text("\(purpose) with \(roomCount) rooms.")
    }
}
