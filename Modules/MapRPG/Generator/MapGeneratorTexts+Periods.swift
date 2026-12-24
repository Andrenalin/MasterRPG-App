// @copyright André Trettin

import Foundation

// The offline texts of the present day and the future.

extension MapGeneratorTexts {
    static func periodConditionLines(_ condition: MapGeneratorCondition) -> [LocalizedStringResource] {
        switch condition {
        case .intact:
            []
        case .worn:
            [
                LocalizedStringResource("Scuffed floors and peeling paint tell of long use.", bundle: .module),
                LocalizedStringResource("Much of the equipment has been patched up more than once.", bundle: .module)
            ]
        case .abandoned:
            [
                LocalizedStringResource("A thick layer of dust lies on everything.", bundle: .module),
                LocalizedStringResource("Whoever worked here left in a hurry.", bundle: .module)
            ]
        case .ruined:
            [
                LocalizedStringResource("The ceiling has come down in places and cables hang loose.", bundle: .module),
                LocalizedStringResource("Broken glass and twisted metal cover the floor.", bundle: .module)
            ]
        }
    }

    static func periodDetails(_ settings: MapGeneratorSettings) -> [LocalizedStringResource] {
        if settings.period == .future {
            return [
                LocalizedStringResource("The air recyclers hiss softly.", bundle: .module),
                LocalizedStringResource("A status light blinks beside the hatch.", bundle: .module),
                LocalizedStringResource("A deep hum runs through the deck plates.", bundle: .module)
            ]
        }
        return [
            LocalizedStringResource("A fluorescent tube flickers overhead.", bundle: .module),
            LocalizedStringResource("The air smells of coffee and old paper.", bundle: .module),
            LocalizedStringResource("Traffic can be heard faintly outside.", bundle: .module)
        ]
    }

    /// The small things that lie in and on a piece.
    static func periodContents(of kind: MapFurnitureKind, period: MapPeriod) -> [LocalizedStringResource] {
        let isFuture = period == .future
        switch kind {
        case .table, .roundTable, .smallTable, .smallRoundTable, .longTable, .coffeeTable, .conferenceTable, .holoTable:
            return isFuture
                ? [LocalizedStringResource("a data pad", bundle: .module), LocalizedStringResource("an empty ration pack", bundle: .module), LocalizedStringResource("a star chart", bundle: .module)]
                : [LocalizedStringResource("a coffee mug", bundle: .module), LocalizedStringResource("a newspaper", bundle: .module), LocalizedStringResource("a set of car keys", bundle: .module)]
        case .officeDesk, .console, .desk:
            return isFuture
                ? [LocalizedStringResource("an access card", bundle: .module), LocalizedStringResource("a data crystal", bundle: .module), LocalizedStringResource("a headset", bundle: .module)]
                : [LocalizedStringResource("a laptop", bundle: .module), LocalizedStringResource("a stack of files", bundle: .module), LocalizedStringResource("an ID badge", bundle: .module), LocalizedStringResource("a mobile phone", bundle: .module)]
        case .bed, .doubleBed, .bunkBed, .sleepPod, .cryoPod:
            return isFuture
                ? [LocalizedStringResource("a thermal blanket", bundle: .module), LocalizedStringResource("a holographic photo", bundle: .module)]
                : [LocalizedStringResource("a paperback", bundle: .module), LocalizedStringResource("a phone charger", bundle: .module)]
        case .wardrobe, .dresser, .locker:
            return isFuture
                ? [LocalizedStringResource("a flight suit", bundle: .module), LocalizedStringResource("a breathing mask", bundle: .module), LocalizedStringResource("a credit chip", bundle: .module)]
                : [LocalizedStringResource("a jacket", bundle: .module), LocalizedStringResource("a gym bag", bundle: .module), LocalizedStringResource("a wallet", bundle: .module)]
        case .shelf, .wallShelf, .palletRack, .crate, .cargoContainer, .pallet, .barrel:
            return isFuture
                ? [LocalizedStringResource("spare power cells", bundle: .module), LocalizedStringResource("sealed ration boxes", bundle: .module), LocalizedStringResource("coolant canisters", bundle: .module)]
                : [LocalizedStringResource("cardboard boxes", bundle: .module), LocalizedStringResource("a toolbox", bundle: .module), LocalizedStringResource("cans of paint", bundle: .module)]
        case .bookcase, .filingCabinet:
            return [LocalizedStringResource("a folder of old reports", bundle: .module), LocalizedStringResource("a locked cash box", bundle: .module)]
        case .kitchenUnit, .refrigerator, .foodDispenser, .cooker:
            return isFuture
                ? [LocalizedStringResource("tubes of nutrient paste", bundle: .module), LocalizedStringResource("a water bulb", bundle: .module)]
                : [LocalizedStringResource("a carton of milk", bundle: .module), LocalizedStringResource("leftover pizza", bundle: .module), LocalizedStringResource("a kitchen knife", bundle: .module)]
        case .medicineCabinet, .hospitalBed, .medPod, .operatingTable:
            return isFuture
                ? [LocalizedStringResource("an injector with stimulant", bundle: .module), LocalizedStringResource("a bio scanner", bundle: .module)]
                : [LocalizedStringResource("bandages", bundle: .module), LocalizedStringResource("a bottle of painkillers", bundle: .module), LocalizedStringResource("a scalpel", bundle: .module)]
        case .weaponRack:
            return isFuture
                ? [LocalizedStringResource("a pulse rifle", bundle: .module), LocalizedStringResource("a stun baton", bundle: .module)]
                : [LocalizedStringResource("a pistol", bundle: .module), LocalizedStringResource("a box of ammunition", bundle: .module), LocalizedStringResource("a flashlight", bundle: .module)]
        case .workbench:
            return isFuture
                ? [LocalizedStringResource("a plasma cutter", bundle: .module), LocalizedStringResource("loose circuit boards", bundle: .module)]
                : [LocalizedStringResource("a cordless drill", bundle: .module), LocalizedStringResource("a roll of duct tape", bundle: .module)]
        case .counter:
            return isFuture
                ? [LocalizedStringResource("a credit reader", bundle: .module)]
                : [LocalizedStringResource("a cash register", bundle: .module), LocalizedStringResource("a visitor book", bundle: .module)]
        case .sofa:
            return [LocalizedStringResource("a television remote", bundle: .module), LocalizedStringResource("a few loose coins", bundle: .module)]
        case .chair, .stool, .armchair, .bench, .toilet, .step, .ladder, .carpet, .roundCarpet, .runner, .furRug:
            return []
        default:
            // A piece that holds nothing of its own still has something lying by it.
            return isFuture
                ? [LocalizedStringResource("a dropped multitool", bundle: .module), LocalizedStringResource("a blinking data chip", bundle: .module), LocalizedStringResource("a coil of cable", bundle: .module)]
                : [LocalizedStringResource("a crumpled receipt", bundle: .module), LocalizedStringResource("a ballpoint pen", bundle: .module), LocalizedStringResource("an empty bottle", bundle: .module)]
        }
    }
}
