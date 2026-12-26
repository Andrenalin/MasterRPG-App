// @copyright André Trettin

#if !os(tvOS) && canImport(Testing)
import CoreData
import CoreRPG
import Foundation
import Testing

@testable import AdventureRPG
import AudioRPG
import CharacterRPG
import GeneratorRPG
import MapRPG
import PdfRPG
import PhotoRPG
import RuleRPG
import SpaceRPG
import TableRPG
import WeatherRPG
@testable import DiceRPG
@testable import RolePlayGameKit

/// Lists written by hand that have to name every module: what is saved before the app quits, and what App Intents and
/// Spotlight know.
@Suite("Every module is in the app's lists")
@MainActor
struct AppModuleListTests {
    private static let moduleByRoot: [String: NetworkModules] = [
        "adventureRoot": AdventureModel.typeId, "audioRoot": AudioModel.typeId, "characterRoot": ValueModel.typeId,
        "diceRoot": .dice, "generatorRoot": .generator, "mapRoot": MapModel.typeId, "pdfRoot": PdfModel.typeId,
        "photoRoot": PhotoModel.typeId, "ruleRoot": RuleModel.typeId, "spaceRoot": SpaceModel.typeId,
        "tableRoot": TableModel.typeId, "weatherRoot": WeatherModel.typeId
    ]

    /// The roots of the modules with items, as `AppModel` holds them. The game root has none of its own.
    private func moduleRoots(of app: AppModel) -> [String: AnyObject] {
        Mirror(reflecting: app).children.reduce(into: [:]) { result, child in
            guard let label = child.label, label.hasSuffix("Root"), label != "gameRoot" else { return }
            result[label] = child.value as AnyObject
        }
    }

    @Test("The save before quitting flushes every module")
    func saveCoversEveryModule() {
        let app = AppModel.previewWithoutDatabase
        let roots = moduleRoots(of: app)
        // `AdventureRootModel.save` flushes its siblings, the generator and itself.
        let saved = app.adventureRoot.siblingModuleRoots.map { ObjectIdentifier($0 as AnyObject) }
            + [ObjectIdentifier(app.adventureRoot), ObjectIdentifier(app.generatorRoot)]

        #expect(Set(roots.keys) == Set(Self.moduleByRoot.keys), "a new module belongs in this test too")
        #expect(Set(saved) == Set(roots.values.map { ObjectIdentifier($0) }))
    }

    @Test("Spotlight and App Intents know the entity of every module")
    func intentsKnowEveryModule() {
        let app = AppModel.previewWithoutDatabase

        MasterRPGSpotlightIndexer.registerIntentSupport(appModel: app)

        for (name, module) in Self.moduleByRoot {
            #expect(IntentEntityIdentifiers.identifier(for: UUID(), module: module) != nil, "\(name)")
        }
        withExtendedLifetime(app) {}
    }
}

/// CloudKit takes a Core Data model only when every attribute can be missing and every relationship is optional and has an
/// inverse. A module that breaks this stops syncing for the whole app.
@Suite("Core Data models fit CloudKit")
struct CloudKitModelRuleTests {
    @Test("Every entity of every module follows the rules")
    @MainActor
    func everyEntity() throws {
        let model = try #require(NSManagedObjectModel.mergedModel(from: DataBaseModel.rpgModuleBundles))
        // More than one entity per module: an empty model would pass every rule below.
        try #require(model.entities.count > DataBaseModel.rpgModuleBundles.count)

        var broken: [String] = []
        for entity in model.entities {
            let name = entity.name ?? "?"
            if !entity.uniquenessConstraints.isEmpty { broken.append("\(name) has a uniqueness constraint") }
            for (key, attribute) in entity.attributesByName
            where !attribute.isTransient && !attribute.isOptional && attribute.defaultValue == nil {
                broken.append("\(name).\(key) is required and has no default")
            }
            for (key, relationship) in entity.relationshipsByName {
                if !relationship.isOptional { broken.append("\(name).\(key) is a required relationship") }
                if relationship.inverseRelationship == nil { broken.append("\(name).\(key) has no inverse") }
                if relationship.isOrdered { broken.append("\(name).\(key) is ordered") }
                if relationship.deleteRule == .denyDeleteRule { broken.append("\(name).\(key) denies deletion") }
            }
        }

        #expect(broken.isEmpty, "\(broken.sorted().joined(separator: "\n"))")
    }
}
#endif
