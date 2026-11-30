// @copyright André Trettin

import Foundation
import Testing
@testable import CoreRPG

@Suite("Foundry durable archive privacy")
struct FoundryVTTArchiveSanitizerTests {
    @Test("Disabled users and chat are absent from the encoded archive")
    func encodedArchiveRecursivelyScrubsPrivateData() throws {
        // Given
        let privateUserValue = "PRIVATE-FOUNDRY-USER-314159"
        let privateChatValue = "PRIVATE-FOUNDRY-CHAT-271828"
        let semanticUserValue = "RULE-SYSTEM-USER-MUST-REMAIN"
        let semanticMessagesValue = "RULE-SYSTEM-MESSAGES-MUST-REMAIN"
        let itemRaw: FoundryJSONValue = .object([
            "_id": .string("item-1"),
            "name": .string("Sword"),
            "ownership": .object(["private": .string(privateUserValue)]),
            "safe": .string("retained"),
        ])
        let item = document(
            id: "foundry://world/test/collection/adventure/Adventure/adventure-1/Item/item-1",
            documentId: "item-1",
            type: .item,
            rawData: itemRaw
        )
        let actorRaw: FoundryJSONValue = .object([
            "_id": .string("actor-1"),
            "name": .string("Hero"),
            "ownership": .object(["default": .integer(0), "private": .string(privateUserValue)]),
            "items": .array([itemRaw]),
            "nested": .array([
                .object(["userId": .string(privateUserValue)]),
                .object(["documentName": .string("User"), "name": .string(privateUserValue)]),
                .object([
                    "documentName": .string("ChatMessage"),
                    "content": .string(privateChatValue),
                ]),
            ]),
            "messages": .array([.object(["content": .string(privateChatValue)])]),
        ])
        let actor = document(
            id: "foundry://world/test/collection/adventure/Adventure/adventure-1/Actor/actor-1",
            documentId: "actor-1",
            type: .actor,
            rawData: actorRaw,
            embeddedDocuments: [item]
        )
        let folder = FoundryDocumentFolder(
            id: "foundry://world/test/collection/adventure/Folder/folder-1",
            documentId: "folder-1",
            name: "People",
            parentId: nil,
            documentType: .actor,
            sort: nil,
            rawData: .object([
                "_id": .string("folder-1"),
                "type": .string("Actor"),
                "permission": .object(["user-secret": .string(privateUserValue)]),
            ])
        )
        let contentCollection = collection(
            id: "adventure",
            type: .adventure,
            documents: [actor],
            folders: [folder],
            rawData: .object([
                "documents": .array([actorRaw]),
                "ownership": .object(["private": .string(privateUserValue)]),
                "chatMessages": .array([.object(["content": .string(privateChatValue)])]),
            ])
        )
        let userDocument = document(
            id: "foundry://world/test/collection/users/User/user-1",
            documentId: "user-1",
            type: .user,
            rawData: .object(["_id": .string("user-1"), "name": .string(privateUserValue)])
        )
        let chatDocument = document(
            id: "foundry://world/test/collection/messages/ChatMessage/chat-1",
            documentId: "chat-1",
            type: .chatMessage,
            rawData: .object(["_id": .string("chat-1"), "content": .string(privateChatValue)])
        )
        let package = FoundryVTTImportPackage(
            kind: .world,
            manifestPath: "world.json",
            manifest: FoundryVTTPackageManifest(
                kind: .world,
                id: "test",
                title: "Test",
                descriptionHTML: nil,
                version: "1",
                systemId: "test",
                compatibility: compatibility,
                rawData: .object([
                    "author": .string("Package Author Must Remain"),
                    "nestedUser": .object([
                        "documentName": .string("User"),
                        "name": .string(privateUserValue),
                    ]),
                    "nestedChat": .object([
                        "documentType": .string("ChatMessage"),
                        "content": .string(privateChatValue),
                    ]),
                ])
            ),
            collections: [
                contentCollection,
                collection(id: "users", type: .user, documents: [userDocument]),
                collection(id: "messages", type: .chatMessage, documents: [chatDocument]),
            ],
            resources: [],
            diagnostics: [],
            statistics: .init(
                collectionCount: 3,
                topLevelDocumentCount: 3,
                embeddedDocumentCount: 1,
                folderCount: 1,
                unknownFieldCount: 0,
                documentCounts: [:]
            ),
            rulePackage: rulePackage(
                privateUserValue: privateUserValue,
                privateChatValue: privateChatValue,
                semanticUserValue: semanticUserValue,
                semanticMessagesValue: semanticMessagesValue
            )
        )

        // When
        let sanitized = FoundryVTTArchiveSanitizer.sanitize(
            package,
            includingChat: false,
            includingUsers: false
        )
        let archiveId = try #require(UUID(uuidString: "8C8BF1A3-D724-4122-B8D6-BEDFEAD3C398"))
        let archive = FoundryImportArchive(
            id: archiveId,
            importedAt: Date(timeIntervalSince1970: 0),
            sourceFileName: "test-world.zip",
            package: sanitized,
            mappings: []
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let encoded = try encoder.encode(archive)
        let encodedText = try #require(String(data: encoded, encoding: .utf8))

        // Then
        #expect(!encodedText.contains(privateUserValue))
        #expect(!encodedText.contains(privateChatValue))
        #expect(!encodedText.contains("\"ownership\""))
        #expect(!encodedText.contains("\"permission\""))
        #expect(!encodedText.contains("\"chatMessages\""))
        #expect(encodedText.contains(semanticUserValue))
        #expect(encodedText.contains(semanticMessagesValue))
        #expect(sanitized.collections.count == 1)
        #expect(sanitized.statistics.collectionCount == 1)
        #expect(sanitized.statistics.topLevelDocumentCount == 1)
        #expect(sanitized.manifest?.rawData["author"]?.stringValue == "Package Author Must Remain")
        let sanitizedActor = try #require(sanitized.documents.first)
        #expect(sanitizedActor.rawData["items"] == nil)
        #expect(sanitizedActor.embeddedDocuments.first?.rawData["safe"]?.stringValue == "retained")
        #expect(sanitized.collections.first?.rawData == nil)
        #expect(
            sanitized.rulePackage?.schemas.first?.fields.map(\.path)
                == ["system.user", "system.messages"]
        )
        #expect(sanitized.rulePackage?.compendiums.first?.rules.count == 1)
        #expect(
            sanitized.rulePackage?.compendiums.first?.rules.first?.effects.first?.changes.map(\.path)
                == ["flags.example-module.messages"]
        )
    }

    @Test("Document metadata is scrubbed without interpreting game-system field names")
    func documentPrivacyIsContextAware() throws {
        // Given
        let privateValue = "PRIVATE-IDENTITY-MUST-BE-SCRUBBED"
        let semanticUser = "SYSTEM-USER-RULE-MUST-REMAIN"
        let semanticMessages = "SYSTEM-MESSAGES-RULE-MUST-REMAIN"
        let actor = document(
            id: "foundry://world/test/collection/actors/Actor/actor-1",
            documentId: "actor-1",
            type: .actor,
            rawData: .object([
                "_id": .string("actor-1"),
                "authorID": .string(privateValue),
                "owners": .array([.string(privateValue)]),
                "playerOwners": .array([.string(privateValue)]),
                "users": .array([.string(privateValue)]),
                "whisper": .array([.string(privateValue)]),
                "messages": .array([.string(privateValue)]),
                "system": .object([
                    "user": .string(semanticUser),
                    "users": .array([.string(semanticUser)]),
                    "messages": .array([.string(semanticMessages)]),
                    "nested": .object([
                        "authorID": .string("semantic-author-field"),
                        "whisper": .string("semantic-whisper-rule"),
                    ]),
                ]),
                "flags": .object([
                    "example-module": .object([
                        "user": .string("module-user-rule"),
                        "messages": .array([.string("module-message-rule")]),
                    ]),
                ]),
            ])
        )
        let package = FoundryVTTImportPackage(
            kind: .world,
            manifestPath: nil,
            manifest: nil,
            collections: [collection(id: "actors", type: .actor, documents: [actor])],
            resources: [],
            diagnostics: [],
            statistics: .init(
                collectionCount: 1,
                topLevelDocumentCount: 1,
                embeddedDocumentCount: 0,
                folderCount: 0,
                unknownFieldCount: 0,
                documentCounts: [:]
            )
        )

        // When
        let sanitized = FoundryVTTArchiveSanitizer.sanitize(
            package,
            includingChat: false,
            includingUsers: false
        )

        // Then
        let raw = try #require(sanitized.documents.first?.rawData)
        #expect(raw["authorID"] == nil)
        #expect(raw["owners"] == nil)
        #expect(raw["playerOwners"] == nil)
        #expect(raw["users"] == nil)
        #expect(raw["whisper"] == nil)
        #expect(raw["messages"] == nil)
        #expect(raw.value(at: "system.user")?.stringValue == semanticUser)
        #expect(raw.value(at: "system.users")?.arrayValue?.first?.stringValue == semanticUser)
        #expect(raw.value(at: "system.messages")?.arrayValue?.first?.stringValue == semanticMessages)
        #expect(raw.value(at: "system.nested.authorID")?.stringValue == "semantic-author-field")
        #expect(raw.value(at: "system.nested.whisper")?.stringValue == "semantic-whisper-rule")
        #expect(raw.value(at: "flags.example-module.user")?.stringValue == "module-user-rule")
        #expect(
            raw.value(at: "flags.example-module.messages")?.arrayValue?.first?.stringValue
                == "module-message-rule"
        )
    }

    // CODE_AUDIT_26 §6.2: Foundry v11/v12 documents name the last editor in `_stats`.
    @Test("The _stats block drops every user id and keeps the version stamps")
    func statsBlockDropsUserIds() throws {
        let userId = "USER-ID-MUST-BE-SCRUBBED"
        let actor = document(
            id: "foundry://world/test/collection/actors/Actor/actor-1",
            documentId: "actor-1",
            type: .actor,
            rawData: .object([
                "_id": .string("actor-1"),
                "_stats": .object([
                    "coreVersion": .string("12.331"),
                    "systemId": .string("dnd5e"),
                    "createdTime": .integer(1_700_000_000_000),
                    "modifiedTime": .integer(1_700_000_100_000),
                    "lastModifiedBy": .string(userId),
                    "createdBy": .string(userId),
                    "updatedBy": .string(userId),
                ]),
            ])
        )
        let package = FoundryVTTImportPackage(
            kind: .world,
            manifestPath: nil,
            manifest: nil,
            collections: [collection(id: "actors", type: .actor, documents: [actor])],
            resources: [],
            diagnostics: [],
            statistics: .init(
                collectionCount: 1,
                topLevelDocumentCount: 1,
                embeddedDocumentCount: 0,
                folderCount: 0,
                unknownFieldCount: 0,
                documentCounts: [:]
            )
        )

        let sanitized = FoundryVTTArchiveSanitizer.sanitize(package, includingChat: false, includingUsers: false)

        let raw = try #require(sanitized.documents.first?.rawData)
        #expect(raw.value(at: "_stats.lastModifiedBy") == nil)
        #expect(raw.value(at: "_stats.createdBy") == nil)
        #expect(raw.value(at: "_stats.updatedBy") == nil)
        #expect(raw.value(at: "_stats.coreVersion")?.stringValue == "12.331")
        #expect(raw.value(at: "_stats.systemId")?.stringValue == "dnd5e")
        let encoded = String(decoding: try JSONEncoder().encode(raw), as: UTF8.self)
        #expect(!encoded.contains(userId))
    }

    @Test("Normalization retains raw array values that were not represented as documents")
    func normalizationKeepsUnrepresentedEmbeddedValues() throws {
        // Given
        let representedRaw: FoundryJSONValue = .object([
            "_id": .string("item-1"),
            "name": .string("Represented"),
        ])
        let parent = document(
            id: "foundry://world/test/collection/actors/Actor/actor-1",
            documentId: "actor-1",
            type: .actor,
            rawData: .object([
                "_id": .string("actor-1"),
                "items": .array([representedRaw, .string("future-format-value")]),
            ]),
            embeddedDocuments: [
                document(
                    id: "foundry://world/test/collection/actors/Actor/actor-1/Item/item-1",
                    documentId: "item-1",
                    type: .item,
                    rawData: representedRaw
                ),
            ]
        )
        let package = FoundryVTTImportPackage(
            kind: .world,
            manifestPath: nil,
            manifest: nil,
            collections: [collection(id: "actors", type: .actor, documents: [parent])],
            resources: [],
            diagnostics: [],
            statistics: .init(
                collectionCount: 1,
                topLevelDocumentCount: 1,
                embeddedDocumentCount: 1,
                folderCount: 0,
                unknownFieldCount: 0,
                documentCounts: [:]
            )
        )

        // When
        let sanitized = FoundryVTTArchiveSanitizer.sanitize(
            package,
            includingChat: true,
            includingUsers: true
        )

        // Then
        let rawItems = try #require(sanitized.documents.first?.rawData["items"]?.arrayValue)
        #expect(rawItems == [.string("future-format-value")])
    }
}

private extension FoundryVTTArchiveSanitizerTests {
    var compatibility: FoundryCompatibility {
        FoundryCompatibility(minimum: nil, verified: "13", maximum: nil)
    }

    func document(
        id: String,
        documentId: String,
        type: FoundryDocumentType,
        rawData: FoundryJSONValue,
        embeddedDocuments: [FoundryDocument] = []
    ) -> FoundryDocument {
        FoundryDocument(
            id: id,
            documentId: documentId,
            documentType: type,
            subtype: nil,
            name: rawData["name"]?.stringValue ?? documentId,
            folderId: nil,
            sort: nil,
            imagePath: nil,
            descriptionHTML: nil,
            parentId: nil,
            embeddedDocuments: embeddedDocuments,
            references: [],
            unknownFieldNames: [],
            rawData: rawData
        )
    }

    func collection(
        id: String,
        type: FoundryDocumentType,
        documents: [FoundryDocument],
        folders: [FoundryDocumentFolder] = [],
        rawData: FoundryJSONValue? = nil
    ) -> FoundryDocumentCollection {
        FoundryDocumentCollection(
            id: id,
            name: id,
            label: id,
            sourcePath: "data/\(id)",
            declaredDocumentType: type,
            documents: documents,
            folders: folders,
            rawData: rawData
        )
    }

    func rulePackage(
        privateUserValue: String,
        privateChatValue: String,
        semanticUserValue: String,
        semanticMessagesValue: String
    ) -> FoundryRulePackage {
        let privateEffect = FoundryRuleEffect(
            id: "effect-1",
            name: "Private effect",
            isDisabled: false,
            transfersToActor: false,
            statuses: [],
            changes: [
                FoundryRuleEffectChange(
                    path: "_stats.createdBy",
                    mode: 2,
                    operand: .string(privateUserValue),
                    priority: nil
                ),
                FoundryRuleEffectChange(
                    path: "flags.example-module.messages",
                    mode: 2,
                    operand: .string(semanticMessagesValue),
                    priority: nil
                ),
            ],
            duration: nil,
            rawData: .object([
                "ownership": .object(["private": .string(privateUserValue)]),
                "messages": .array([.string(privateChatValue)]),
            ])
        )
        let retainedRule = FoundryRuleDefinition(
            id: "pack.Item.item-1",
            documentId: "item-1",
            packName: "pack",
            documentType: "Item",
            subtype: "equipment",
            category: .equipment,
            name: "Item",
            descriptionHTML: nil,
            imagePath: nil,
            folderId: nil,
            values: [
                FoundryRuleValue(path: "system.user", value: .string(semanticUserValue)),
                FoundryRuleValue(
                    path: "system.messages",
                    value: .array([.string(semanticMessagesValue)])
                ),
            ],
            tags: [],
            references: [
                FoundryRuleReference(
                    kind: .uuid,
                    sourcePath: "system.link",
                    rawToken: "@UUID[User.user-1]",
                    target: "User.user-1",
                    label: nil,
                    packName: nil,
                    documentId: "user-1"
                ),
            ],
            embeddedRules: [],
            effects: [privateEffect],
            rawData: .object([
                "_id": .string("item-1"),
                "ownership": .object(["private": .string(privateUserValue)]),
                "system": .object([
                    "user": .string(semanticUserValue),
                    "messages": .array([.string(semanticMessagesValue)]),
                ]),
                "future": .object([
                    "documentType": .string("ChatMessage"),
                    "content": .string(privateChatValue),
                ]),
            ])
        )
        let chatRule = FoundryRuleDefinition(
            id: "pack.ChatMessage.chat-1",
            documentId: "chat-1",
            packName: "pack",
            documentType: "ChatMessage",
            subtype: "message",
            category: .equipment,
            name: "Private chat",
            descriptionHTML: privateChatValue,
            imagePath: nil,
            folderId: nil,
            values: [],
            tags: [],
            references: [],
            embeddedRules: [],
            effects: [],
            rawData: .object(["content": .string(privateChatValue)])
        )
        return FoundryRulePackage(
            manifest: FoundrySystemManifest(
                id: "test",
                title: "Test",
                description: nil,
                version: "1",
                compatibility: compatibility,
                packs: [],
                rawData: .object([
                    "author": .string("Rule package author"),
                    "nested": .object([
                        "documentName": .string("User"),
                        "name": .string(privateUserValue),
                    ]),
                ])
            ),
            manifestPath: "system.json",
            templatePath: "template.json",
            templateData: .object([
                "Actor": .object([
                    "system": .object([
                        "user": .string(semanticUserValue),
                        "messages": .array([.string(semanticMessagesValue)]),
                    ]),
                ]),
            ]),
            schemas: [
                FoundryRuleSchema(
                    documentType: "Item",
                    subtype: "equipment",
                    inheritedTemplates: [],
                    fields: [
                        FoundryRuleField(
                            path: "ownership.default",
                            valueKind: .string,
                            defaultValue: .string(privateUserValue)
                        ),
                        FoundryRuleField(
                            path: "system.user",
                            valueKind: .string,
                            defaultValue: .string(semanticUserValue)
                        ),
                        FoundryRuleField(
                            path: "system.messages",
                            valueKind: .array,
                            defaultValue: .array([.string(semanticMessagesValue)])
                        ),
                    ],
                    rawData: .object([
                        "system": .object([
                            "user": .string(semanticUserValue),
                            "messages": .array([.string(semanticMessagesValue)]),
                        ]),
                    ])
                ),
            ],
            compendiums: [
                FoundryCompendium(
                    manifest: FoundryPackManifest(
                        name: "pack",
                        label: "Pack",
                        path: "packs/pack",
                        documentType: "Item",
                        systemId: "test"
                    ),
                    rules: [retainedRule, chatRule],
                    folders: []
                ),
            ],
            assetPaths: [],
            licensePaths: [],
            diagnostics: []
        )
    }
}

/// CODE_AUDIT_31 §6.2: an asset only an excluded chat message referenced stayed in the package.
@Suite("Code audit 31: privacy-filtered Foundry resources")
struct CodeAudit31FoundryResourceTests {
    private func document(_ id: String, type: FoundryDocumentType, image: String) -> FoundryDocument {
        FoundryDocument(
            id: "\(type.rawValue)/\(id)", documentId: id, documentType: type, subtype: nil, name: id,
            folderId: nil, sort: 0, imagePath: image, descriptionHTML: nil, parentId: nil,
            embeddedDocuments: [], references: [], unknownFieldNames: [],
            rawData: .object(["_id": .string(id), "img": .string(image)])
        )
    }

    private func resource(_ path: String) -> FoundryPackageResource {
        FoundryPackageResource(logicalPath: path, packagePath: path, location: .packaged, byteCount: 1, sha256: nil)
    }

    @Test("A chat-only image leaves with the chat; a kept document's image stays")
    func chatOnlyResourceIsRemoved() {
        let package = FoundryVTTImportPackage(
            kind: .world, manifestPath: nil, manifest: nil,
            collections: [
                FoundryDocumentCollection(id: "actors", name: "actors", label: "Actors", sourcePath: "data/actors",
                                          declaredDocumentType: .actor, documents: [document("hero", type: .actor, image: "art/hero.png")], folders: []),
                FoundryDocumentCollection(id: "messages", name: "messages", label: "Messages", sourcePath: "data/messages",
                                          declaredDocumentType: .chatMessage, documents: [document("whisper", type: .chatMessage, image: "chat/secret.png")], folders: [])
            ],
            resources: [resource("art/hero.png"), resource("chat/secret.png")],
            diagnostics: [],
            statistics: .init(collectionCount: 2, topLevelDocumentCount: 2, embeddedDocumentCount: 0, folderCount: 0, unknownFieldCount: 0, documentCounts: [:])
        )

        let sanitized = FoundryVTTArchiveSanitizer.sanitize(package, includingChat: false, includingUsers: true)

        #expect(sanitized.resources.map(\.logicalPath) == ["art/hero.png"])
        #expect(FoundryVTTArchiveSanitizer.sanitize(package, includingChat: true, includingUsers: true).resources.count == 2)
    }
}
