// @copyright André Trettin

import CoreRPG
import Foundation
import Testing

@testable import CharacterRPG

/// Value and Character versions decide whether players get them again, so each has a value written down: change it only on
/// purpose.
@Suite("Golden Character version values")
@MainActor
struct GoldenCharacterVersionTests {
    private let id = UUID(uuid: (1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16))

    @Test("The version of a Value is the same in every build")
    func value() {
        let value = ValueModel.empty(id)
        value.name = "Strength"
        value.description = "Raw power."

        #expect(value.version == 1_822_699_570_867_085_527)
    }

    @Test("The version of a Character's package is the same in every build and does not depend on the order")
    func package() {
        let first = CharacterPackageVersion.Component(id: id, version: 7)
        let second = CharacterPackageVersion.Component(id: UUID(uuid: (2, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16)), version: 9)

        #expect(CharacterPackageVersion.digest([first, second]) == -411_695_122_688_290_630)
        #expect(CharacterPackageVersion.digest([second, first]) == -411_695_122_688_290_630)
    }
}
