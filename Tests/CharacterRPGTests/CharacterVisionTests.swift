// @copyright André Trettin

#if canImport(Testing)
import CoreRPG
import Foundation
import Testing

@testable import CharacterRPG

@MainActor
@Suite("Character sight")
struct CharacterVisionTests {
    @Test("A new Character has normal sight; the sight picked is kept through a copy, a duplicate and a package")
    func kept() throws {
        let model = ValueModel(id: UUID(), name: "Lia")
        #expect(model.vision == .normal)
        #expect(model.traits.vision == .normal)

        model.vision = .dark
        #expect(model.copy().vision == .dark)
        #expect(model.duplicate().vision == .dark)
        #expect(ValueSnapshot(model).makeModel().vision == .dark)
        let decoded = try JSONDecoder().decode(ValueModel.self, from: JSONEncoder().encode(model))
        #expect(decoded.vision == .dark)
        #expect(!model.isSame(ValueModel(id: model.id, name: "Lia")))
    }

    @Test("A package from before Characters had a sight is read with normal sight")
    func olderPackage() throws {
        let data = try JSONEncoder().encode(ValueModel(id: UUID(), name: "Old"))
        var json = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        json["_vision_"] = nil
        let decoded = try JSONDecoder().decode(ValueModel.self, from: JSONSerialization.data(withJSONObject: json))
        #expect(decoded.vision == .normal)
    }
}
#endif
