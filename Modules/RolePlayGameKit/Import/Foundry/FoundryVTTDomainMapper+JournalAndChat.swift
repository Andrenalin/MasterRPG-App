// @copyright André Trettin

import AdventureRPG
import AudioRPG
import CharacterRPG
import CoreRPG
import DiceRPG
import Foundation
import MapRPG
import Observation
import PdfRPG
import PhotoRPG
import RuleRPG
import SpaceRPG
import SwiftUI
import TableRPG
import UniformTypeIdentifiers

// The journal, card, combat, macro and chat mapping, split out of FoundryVTTDomainMapper+Documents.swift. See CODE_AUDIT_29 §9.9.

extension FoundryMappingState {
    func mapJournal(_ document: FoundryDocument) {
        let id = stableId("\(document.id)#journal")
        let model = AdventureModel.empty(id)
        model.name = document.name
        model.description = safeText(document.descriptionHTML)
        model.tags = foundryTags(document)
        model.category = .adventure
        model.parentId = folderId(for: document, module: .adventure)
        let pages = document.embeddedDocuments.filter { $0.documentType == .journalEntryPage }
        if pages.isEmpty {
            model.entries = [AdventureEntryModel(
                id: stableId("\(document.id)#content"),
                // Names are inert text, like Rule names. See CODE_AUDIT_30 §6.1.
                name: inertText(document.name),
                content: safeText(document.descriptionHTML)
            )]
        } else {
            model.entries = pages.map { page in
                var content = safeText(page.descriptionHTML)
                let sourcePath = page.rawData["src"]?.stringValue
                    ?? page.rawData.value(at: "image.src")?.stringValue
                    ?? page.rawData.value(at: "video.src")?.stringValue
                if let link = assetLink(path: sourcePath) {
                    content += "\(content.isEmpty ? "" : "\n\n")\(link)"
                }
                let entry = AdventureEntryModel(
                    id: stableId("\(page.id)#entry"),
                    name: inertText(page.name),
                    // `safeText` rewrote the links already. See CODE_AUDIT_29 §9.6.
                    content: content
                )
                recordMapping(sourceId: page.id, module: .adventure, itemId: id, entryId: entry.id)
                return entry
            }
        }
        add(model, module: .adventure, sourceId: document.id)
    }

    func mapCards(_ document: FoundryDocument) {
        let id = stableId("\(document.id)#cards")
        let model = TableModel.empty(id)
        model.name = document.name
        model.description = safeText(document.descriptionHTML)
        model.tags = foundryTags(document)
        model.category = .collection
        model.parentId = folderId(for: document, module: .table)
        model.entries = document.embeddedDocuments
            .filter { $0.documentType == .card }
            .map { card in
                var entry = TableEntryModel.empty(stableId("\(card.id)#card-entry"))
                entry.name = inertText(card.name)
                // Since Foundry 10 a card has no picture or words of its own: they are on its faces and its back.
                let faces = card.rawData["faces"]?.arrayValue ?? []
                let shownFace = card.rawData["face"]?.integerValue.map { Int(clamping: $0) } ?? 0
                let face = faces.indices.contains(shownFace) ? faces[shownFace] : faces.first
                let picture = card.imagePath ?? face?["img"]?.stringValue ?? card.rawData.value(at: "back.img")?.stringValue
                var content = safeText(card.descriptionHTML)
                for text in faces.map({ safeText($0["text"]?.stringValue) }) where !text.isEmpty && !content.contains(text) {
                    content += "\(content.isEmpty ? "" : "\n\n")\(text)"
                }
                if let link = assetLink(path: picture) {
                    content += "\(content.isEmpty ? "" : "\n")\(link)"
                }
                let state = [
                    card.rawData["drawn"]?.boolValue.map { "Drawn: \($0 ? "yes" : "no")" },
                    card.rawData["sort"]?.integerValue.map { "Sort: \($0)" }
                ].compactMap { $0 }.joined(separator: "; ")
                entry.content = [content, state].filter { !$0.isEmpty }.joined(separator: "\n")
                recordMapping(sourceId: card.id, module: .table, itemId: id, entryId: entry.id)
                return entry
            }
        add(model, module: .table, sourceId: document.id)
    }

    func mapCombat(_ document: FoundryDocument) {
        let id = stableId("\(document.id)#combat")
        let model = AdventureModel.empty(id)
        model.name = document.name.isEmpty ? "Combat" : document.name
        model.description = "Imported Foundry combat state. It is reference material and does not become a live MasterRPG encounter."
        model.tags = foundryTags(document)
        model.category = .scenario
        model.parentId = folderId(for: document, module: .adventure)
        model.entries = document.embeddedDocuments
            .filter { $0.documentType == .combatant }
            .map { combatant in
                let entry = AdventureEntryModel(
                    id: stableId("\(combatant.id)#combat-entry"),
                    name: combatant.name.isEmpty ? "Combatant" : inertText(combatant.name),
                    content: combatantSummary(combatant)
                )
                recordMapping(sourceId: combatant.id, module: .adventure, itemId: id, entryId: entry.id)
                return entry
            }
        add(model, module: .adventure, sourceId: document.id)
    }

    func mapMacro(_ document: FoundryDocument) {
        let id = stableId("\(document.id)#macro")
        let model = AdventureModel.empty(id)
        model.name = document.name
        model.description = "Foundry macro imported as non-executable text."
        model.tags = foundryTags(document) + ["Non-executable"]
        model.category = .supplement
        model.parentId = folderId(for: document, module: .adventure)
        let command = document.rawData["command"]?.stringValue ?? ""
        model.entries = [AdventureEntryModel(
            id: stableId("\(document.id)#macro-source"),
            name: "Source (never executed)",
            content: inertCodeBlock(command)
        )]
        add(model, module: .adventure, sourceId: document.id, warnings: [String(localized: "Macro code is stored as text and is never executed.", bundle: .module)])
    }

    func mapChatTranscript(_ collection: FoundryDocumentCollection) {
        let messages = collection.documents.filter { $0.documentType == .chatMessage }
        guard !messages.isEmpty else { return }
        let id = stableId("\(collection.id)#chat-transcript")
        let model = AdventureModel.empty(id)
        model.name = "\(inertText(collection.label)) – Chat transcript"
        model.description = "Foundry chat history. Review private, blind, and whispered messages before sharing."
        model.tags = ["Foundry VTT", "Private import"]
        model.category = .supplement
        model.entries = messages.map { message in
            let speaker = message.rawData.value(at: "speaker.alias")?.stringValue ?? message.name
            let timestamp = message.rawData["timestamp"]?.integerValue
            let content = message.rawData["content"]?.stringValue ?? message.descriptionHTML ?? ""
            let dateText = timestamp.map { FoundryStoredText.date(Date(timeIntervalSince1970: TimeInterval($0 / 1_000))) }
            let title = [speaker, dateText]
                .compactMap { $0 }
                // The speaker alias is a name: inert, so it cannot form a link.
                // See CODE_AUDIT_31 §6.1.
                .map(inertText)
                .filter { !$0.isEmpty }
                .joined(separator: " – ")
            let entry = AdventureEntryModel(
                id: stableId("\(message.id)#chat-entry"),
                name: title.isEmpty ? "Message" : title,
                content: safeText(content)
            )
            recordMapping(sourceId: message.id, module: .adventure, itemId: id, entryId: entry.id)
            return entry
        }
        add(model, module: .adventure, sourceId: "\(collection.id)#chat")
    }
}
