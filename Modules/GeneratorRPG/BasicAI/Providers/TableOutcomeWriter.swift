// @copyright André Trettin

#if !os(tvOS)

import CoreRPG
import Foundation
import FoundationModels
import NaturalLanguage
import os.log

/// Writes the result of a finished table generation for people with the on-device model: a short
/// name for what was generated and its details. A nested loot table gives "Beutetabelle E:
/// Rüstungen / Bonus + 1 / kein Effekt" in code; written, it reads "Rüstung" and "magisch +1".
public struct TableOutcomeWriter: TableOutcomeWriting {
    public init() {}

    /// Low, like the table summary: the same roll should read the same in every run.
    static let generationOptions = GenerationOptions(temperature: 0.3)

    /// Least probability of the dominant language before the entries count as written in it.
    static let minimumLanguageConfidence = 0.5

    /// Longest name kept. A longer one is a sentence or a list, not a name.
    static let maximumNameWords = 6

    public var isAvailable: Bool {
        SystemLanguageModel.default.availability == .available
    }

    public func readableOutcome(tableName: String, nodes: [TableOutcomeNode]) async throws -> TableReadableOutcome? {
        try AnalyzerRunner.requireModel()
        let material = Self.materialText(tableName: tableName, nodes: nodes)
        guard !material.isEmpty else { return nil }
        let language = await Self.language(of: material)
        let instructions = Self.instructions(language: language)
        let prompt = Self.prompt(material: material, language: language)

        let generation = try await AnalyzerRunner.run(subject: .table) {
            do {
                let session = LanguageModelSession(instructions: instructions)
                return try await session.respond(
                    to: prompt,
                    generating: TableOutcomeGeneration.self,
                    options: Self.generationOptions
                ).content
            } catch where FoundationModelsErrorHandler.Kind(error) == .guardrailViolation {
                // Measured: an NPC roll (Townsfolk, Dwarf, Blacksmith, a humming quirk) hit the
                // output guardrail in 5 of 5 runs, with or without "war" and "Race" in it; a
                // retry under the default guardrails did not help. Only the permissive mode lets
                // it through, and it covers plain-text answers only.
                Logger.generatorRPG.notice("Table outcome hit the guardrail, writing it as text under permissive guardrails")
                return try await Self.permissiveGeneration(instructions: instructions, prompt: prompt)
            }
        }
        let things = Self.rolledThings(nodes)
        let lines = Self.detailLines(nodes)
        let details = lines.flatMap { $0.components(separatedBy: Self.chainSeparator) }
        var thing = Self.groundedThing(generation.thing, in: details, rolledThings: things)
        var named = generation
        if Self.cleaned(generation) == nil, let thing {
            // Measured: a name of more than six words ("Magische Stiefel der Schnelligkeit und …").
            named.name = thing
        }
        guard let cleaned = Self.cleaned(named) else {
            Logger.generatorRPG.notice("Table outcome writer returned no usable name, keeping the plain outcome")
            return nil
        }
        var name = cleaned.name
        if let thing, !Self.names(thing, in: name) {
            // Measured: the name fell back to the kind ("Waffe" for a short sword, "Trank" for a
            // poison, "Feuerlanze" for a wand with that spell) while the thing was named right.
            name = thing
        }
        // "Waffen mit +3": the plural list entry inside the name counts as repeating it.
        let nameWords = Self.words(name)
        let repeatsRolledThing = things.contains { thing in
            thing.caseInsensitiveCompare(name) == .orderedSame
                || (Self.isPluralEntry(thing) && nameWords.contains(Self.words(thing).first ?? ""))
        }
        // The rolled entry or the first detail says what the thing is (`nameSources`); a later
        // detail is an effect of it.
        let nameSources = Self.nameSources(lines: lines, titles: Self.rolledTitles(nodes), rolledThings: things)
        if repeatsRolledThing || !Self.isNameBacked(name, by: nameSources) {
            // The name only repeats the rolled list entry ("Trank" for a poison, "Waffen") or is
            // about something else ("Magischer Schatz" for "Gegenstände"): a focused question
            // names the thing, else the rolled thing in the singular, as the user asked
            // ("Rüstungen" → "Rüstung").
            // A name of a later result ("Magischer Zauber Licht" for a scroll) is first repaired,
            // which keeps that result in it ("Schriftrolle des Lichts").
            let repaired = repeatsRolledThing
                ? nil
                : try await repairedName(name, material: material, rolledThings: things, heads: nameSources, language: language)
            let exact = repaired == nil
                ? try await exactThing(material: material, rolledThings: things, details: nameSources, language: language)
                : nil
            let singular = repaired == nil && exact == nil ? try await singularName(of: things, language: language) : nil
            let replacement = repaired ?? exact ?? singular
            Logger.generatorRPG.debug("Table outcome name replaced: \(name, privacy: .private) → \(replacement ?? "", privacy: .private)")
            name = replacement ?? things.joined(separator: ", ")
            // The replaced name is no longer the thing: its words ("Heldenglück") belong in a group.
            thing = name
        }
        // Asked with the name alone and with the rolled entry: alone, "Gift" read as a present;
        // with the rolled "Waffe" beside it, arrows were sorted as a weapon.
        var isUsedUp = try await isUsedUp(name, rolledThings: [])
        if !isUsedUp, !things.isEmpty {
            isUsedUp = try await self.isUsedUp(name, rolledThings: things)
        }
        return Self.grounded(
            TableReadableOutcome(name: name, groups: cleaned.groups),
            usage: TableOutcomeUsage(isUsedUp: isUsedUp, count: generation.count, thing: thing ?? name),
            lines: lines,
            rolledThings: things,
            material: material,
            language: language
        )
    }

    // MARK: - Focused questions

    /// The found thing from a focused question when the main answer named only the rolled list
    /// entry: "Gift" for "Trank" with "Gift (PW: 20, keine Abwehr)!", "Waffe" for "Waffen".
    /// `nil` when the answer is not backed by the roll or is the plural list entry again.
    func exactThing(material: String, rolledThings: [String], details: [String], language: String?) async throws -> String? {
        let instructions = """
        You name the thing found in a roll on random tables of a tabletop role-playing game: the \
        most exact object the details name, in the singular, in 1 to 4 words. A bonus, a talent, a \
        spell or an effect alone is no object; then name the rolled thing in the singular.
        Examples: rolled "Weapons" with details "Bonus +1" gives "Weapon"; rolled "Potion" with \
        details "Venom (DC 15)!" gives "Venom"; rolled "Weapon" with details "Ranged weapon › \
        Crossbow, heavy" gives "Heavy Crossbow". Answer with the name only.
        \(UntrustedPromptText.instruction)
        """
        let prompt = """
        \(UntrustedPromptText.fenced(material))

        Name the found thing\(language.map { " in \($0)" } ?? "").
        """
        do {
            let answer = try await Self.askText(instructions: instructions, prompt: prompt)
            guard let thing = Self.cleaned(
                      TableOutcomeGeneration(thing: "", name: answer, count: "", groups: [])
                  )?.name,
                  thing.split(whereSeparator: \.isWhitespace).count <= 4,
                  Self.isNameBacked(thing, by: rolledThings + details) else {
                return nil
            }
            // The plural list entry again ("Waffen") is no answer; the singular call does better.
            let repeatsPlural = rolledThings.contains {
                $0.caseInsensitiveCompare(thing) == .orderedSame && Self.looksPlural($0)
            }
            return repeatsPlural ? nil : thing
        } catch {
            try Task.checkCancellation()
            Logger.generatorRPG.notice("Table outcome thing question failed: \(error.localizedDescription, privacy: .private)")
            return nil
        }
    }

    /// `name` repaired to name the rolled thing, keeping its other words, from a focused question;
    /// `nil` when the answer is not backed by `heads` (the rolled thing or the first result) or the
    /// question fails. Only a cancellation is thrown.
    func repairedName(
        _ name: String, material: String, rolledThings: [String], heads: [String], language: String?
    ) async throws -> String? {
        guard !rolledThings.isEmpty else { return nil }
        let instructions = """
        You correct the name of a thing found in a roll on random tables of a tabletop role-playing \
        game. The name must say what the thing is: the rolled thing in the singular, or the object \
        its details name. Keep the details the name already gives, such as a spell. Use 1 to 5 words.
        Examples: rolled "Scroll", name "Magic Spell Light" gives "Scroll of Light"; rolled \
        "Weapons", name "Sneaking" gives "Weapon of Sneaking". Answer with the name only.
        \(UntrustedPromptText.instruction)
        """
        let prompt = """
        \(UntrustedPromptText.fenced("\(material)\nName: \(name)"))

        Correct the name\(language.map { " in \($0)" } ?? "").
        """
        do {
            let answer = try await Self.askText(instructions: instructions, prompt: prompt)
            guard let repaired = Self.cleaned(
                      TableOutcomeGeneration(thing: "", name: answer, count: "", groups: [])
                  )?.name,
                  repaired.split(whereSeparator: \.isWhitespace).count <= 5,
                  Self.isNameBacked(repaired, by: heads),
                  !rolledThings.contains(where: { $0.caseInsensitiveCompare(repaired) == .orderedSame }) else {
                return nil
            }
            return repaired
        } catch {
            try Task.checkCancellation()
            Logger.generatorRPG.notice("Table outcome name repair failed: \(error.localizedDescription, privacy: .private)")
            return nil
        }
    }

    /// Whether a rolled list entry is one word with a clear plural ending ("Waffen", "Potions"),
    /// so a name holding it holds a plural. "Waffe" and "Schriftrolle" are not.
    static func isPluralEntry(_ entry: String) -> Bool {
        let entryWords = words(entry)
        guard entryWords.count == 1, let word = entryWords.first, word.count > 4 else { return false }
        return word.hasSuffix("en") || word.hasSuffix("s")
    }

    /// Whether a list entry reads as a plural: German and English plural endings. Only used to
    /// decide whether to ask for the singular, never to change a word.
    static func looksPlural(_ word: String) -> Bool {
        let lower = word.lowercased()
        return ["en", "e", "s", "er"].contains { lower.hasSuffix($0) } && lower.count > 4
    }

    /// A focused question answered as plain text under `.permissiveContentTransformations`.
    /// Measured: under the default guardrails every question about "Waffen" (weapons) failed, and
    /// the permissive mode covers plain-text answers only. The first line, Markdown cut.
    static func askText(instructions: String, prompt: String) async throws -> String {
        let model = SystemLanguageModel(guardrails: .permissiveContentTransformations)
        let session = LanguageModelSession(model: model, instructions: instructions)
        let text = try await session.respond(to: prompt, options: singularOptions).content
        let line = text.split(whereSeparator: \.isNewline).first.map(String.init) ?? ""
        return line.replacing("*", with: "")
    }

    /// The kinds of things that are used up when used (`isUsedUp`).
    static let usedUpKinds: Set<String> = ["potion", "scroll", "ammunition", "food", "poison"]

    /// Whether `name` is used up when used, from a focused question for its kind, one English
    /// word, checked against `usedUpKinds`. Measured: in the main answer the model marked potions
    /// but not scrolls as used up; asked yes or no (guided or as text) it said "no" for scrolls
    /// and flipped on arrows.
    func isUsedUp(_ name: String, rolledThings: [String]) async throws -> Bool {
        let instructions = """
        You sort a found thing of a tabletop role-playing game, named in any language, into one \
        kind: potion, scroll, ammunition, food, poison, weapon, armor, jewelry, clothing, wand or \
        item. Answer with that one English word only.
        \(UntrustedPromptText.instruction)
        """
        let phrase = ([name] + rolledThings).joined(separator: ", ")
        do {
            let answer = try await Self.askText(
                instructions: instructions,
                prompt: "\(UntrustedPromptText.fenced(phrase))\n\nWhich kind is this thing?"
            )
            let kind = answer.trimmingCharacters(in: .whitespaces.union(.punctuationCharacters)).lowercased()
            return Self.usedUpKinds.contains { kind.hasPrefix($0) }
        } catch {
            try Task.checkCancellation()
            Logger.generatorRPG.notice("Table outcome used-up question failed: \(error.localizedDescription, privacy: .private)")
            return false
        }
    }

    // MARK: - Permissive text answer

    /// The answer layout of `permissiveGeneration`.
    static let textLayout = """
    Answer in this layout and nothing else, one group per line:
    Thing: <the found object>
    Name: <the name>
    Count: <how many were found, or nothing>
    - <group name>: <group content>
    """

    /// The outcome as two text lines under `.permissiveContentTransformations`, read back by
    /// `textOutcome(from:)`. Throws `declinedByModel` when the lines are missing, which is how a
    /// refusal reads.
    static func permissiveGeneration(instructions: String, prompt: String) async throws -> TableOutcomeGeneration {
        let model = SystemLanguageModel(guardrails: .permissiveContentTransformations)
        let session = LanguageModelSession(model: model, instructions: instructions)
        let text = try await session.respond(to: prompt + "\n\n" + textLayout, options: generationOptions).content
        guard let generation = textOutcome(from: text) else {
            throw PhotoSummaryAnalysisError.declinedByModel
        }
        return generation
    }

    /// The name and groups in a "Name: …" / "- group: content" answer; Markdown bold cut, a group
    /// line without a colon kept as an unnamed group. `nil` without a name line.
    static func textOutcome(from text: String) -> TableOutcomeGeneration? {
        var name: String?
        var thing = ""
        var count = ""
        var groups: [TableOutcomeGenerationGroup] = []
        for rawLine in text.split(whereSeparator: \.isNewline) {
            let line = rawLine.replacing("*", with: "").trimmingCharacters(in: .whitespaces)
            let isGroupLine = line.hasPrefix("-") || line.hasPrefix("•")
            let body = isGroupLine ? line.dropFirst().trimmingCharacters(in: .whitespaces) : line
            let colon = body.firstIndex(of: ":")
            let label = colon.map { body[..<$0].trimmingCharacters(in: .whitespaces) } ?? ""
            let value = colon.map { body[body.index(after: $0)...].trimmingCharacters(in: .whitespaces) } ?? body
            switch (isGroupLine, label.lowercased()) {
            case (false, "name"): name = value
            case (false, "thing"): thing = value
            case (false, "count"): count = value
            case (true, _) where !body.isEmpty: groups.append(TableOutcomeGenerationGroup(name: label, content: value))
            default: continue
            }
        }
        guard let name, !name.isEmpty else { return nil }
        return TableOutcomeGeneration(thing: thing, name: name, count: count, groups: groups)
    }

    /// Greedy: a singular has one right answer.
    static let singularOptions = GenerationOptions(samplingMode: .greedy)

    /// Most words the magic name may add to the thing ("Magischer").
    static let maximumMagicWords = 2

    /// `thing` with "magic" before it, agreeing with it, from a small generation ("Hammer" →
    /// "Magischer Hammer"). Code cannot tell the gender of a German noun, and Foundation's
    /// grammar agreement leaves "magisch Hammer" as it is (tested). `nil` when the generation
    /// fails or its answer is not `thing` with at most `maximumMagicWords` more words; only a
    /// cancellation is thrown.
    public func magicName(of thing: String) async throws -> String? {
        try AnalyzerRunner.requireModel()
        let instructions = """
        You put the adjective "magic" before the name of a found thing of a tabletop role-playing \
        game, in the language of the name and inflected to agree with it, without an article. \
        Keep the name as it is. Examples: "Hammer" gives "Magischer Hammer", "Kurzschwert" gives \
        "Magisches Kurzschwert", "Axt" gives "Magische Axt", "Stiefel" gives "Magische Stiefel", \
        "Longsword" gives "Magic Longsword". Answer with the phrase only.
        \(UntrustedPromptText.instruction)
        """
        let prompt = """
        \(UntrustedPromptText.fenced(thing))

        Put "magic" before this name.
        """
        do {
            let answer = Self.clean(try await Self.askText(instructions: instructions, prompt: prompt))
            let extraWords = Self.words(answer).count - Self.words(thing).count
            guard answer.range(of: thing, options: .caseInsensitive) != nil,
                  (1...Self.maximumMagicWords).contains(extraWords) else {
                Logger.generatorRPG.notice("Table outcome magic name was no form of the thing")
                return nil
            }
            return answer
        } catch {
            try Task.checkCancellation()
            Logger.generatorRPG.notice("Table outcome magic name failed: \(error.localizedDescription, privacy: .private)")
            return nil
        }
    }

    /// `things` in the singular from a second, small generation ("Gegenstände" → "Gegenstand").
    /// `nil` when the generation fails or its answer is no form of `things`; only a cancellation
    /// is thrown.
    func singularName(of things: [String], language: String?) async throws -> String? {
        guard !things.isEmpty else { return nil }
        let phrase = things.joined(separator: ", ")
        let instructions = """
        You give the singular of a word or phrase from a table of a tabletop role-playing game. \
        Keep its language and its words; only change a plural into the singular. Examples: \
        "Potions" gives "Potion", "Rüstungen" gives "Rüstung", "Bögen" gives "Bogen". Answer with \
        the singular only.
        \(UntrustedPromptText.instruction)
        """
        let prompt = """
        \(UntrustedPromptText.fenced(phrase))

        Give the singular of this phrase\(language.map { " in \($0)" } ?? "").
        """
        do {
            let answer = try await Self.askText(instructions: instructions, prompt: prompt)
            guard let singular = Self.cleaned(
                      TableOutcomeGeneration(thing: "", name: answer, count: "", groups: [])
                  )?.name,
                  Self.isGrounded(name: singular, in: things) else { return nil }
            return singular
        } catch {
            try Task.checkCancellation()
            Logger.generatorRPG.notice("Table outcome singular failed: \(error.localizedDescription, privacy: .private)")
            return nil
        }
    }

    // MARK: - Prompt

    /// The roll as the model reads it best: the rolled thing (the results of the top table), then
    /// one line per detail (`detailLines`). Measured on the evaluation:
    /// - given the nested tree as indented "table → result" lines, the model named the result
    ///   after the deepest table ("Schleichen" for a +2 weapon with a sneaking bonus) and dropped
    ///   the shallow details in every run;
    /// - given the details as "- kind: result" lines, it copied the lines into the content;
    /// - given every result as its own line, it could not tell which values belong to which
    ///   effect, so the lines are chains now, one per effect.
    /// Results that only say there is nothing (`TableOutcomeSimplifier.isNothing`) are left out: the instruction alone
    /// kept "kein Effekt" in every run.
    static func materialText(tableName: String, nodes: [TableOutcomeNode]) -> String {
        let things = rolledThings(nodes)
        let details = detailLines(nodes)
        var lines: [String] = []
        if !things.isEmpty {
            lines.append("Rolled: \(things.joined(separator: ", "))")
        }
        if !details.isEmpty {
            lines.append("Details:")
            lines.append(contentsOf: details.map { "- \($0)" })
        }
        return lines.joined(separator: "\n")
    }

    /// Leads from a result to what it rolled in a detail line.
    static let chainSeparator = " › "

    /// The details of the roll, one line per effect: a chain from a result to what it rolled
    /// ("Freiaktion › Waffe ziehen", "Bonus › Kampfwert › Schießen, +2 Bonus"). A chain splits
    /// where a result rolled several tables of which some roll on; results of tables that roll
    /// nothing further are joined with commas. Left out:
    /// - results that say there is nothing ("kein Effekt");
    /// - a result that rolled more tables when it only counts them ("2 Effekte") or starts by
    ///   saying there is nothing ("kein Bonus, aber 1 Effekt"): the tables it rolled are the effects;
    /// - a result that only repeats the rolled thing ("Waffen" for "Waffe").
    /// A table rolled by an empty result (an entry that only links tables) adds its title, which
    /// then carries the information ("Zauber, seltene").
    static func detailLines(_ nodes: [TableOutcomeNode]) -> [String] {
        let things = rolledThings(nodes)
        var lines: [String] = []

        func emit(_ parts: [String]) {
            var parts = parts
            if parts.count >= 2, let first = parts.first, let lastWord = words(first).last,
               TableOutcomeSimplifier.linkingWords.contains(lastWord), let leaf = parts.popLast() {
                // "Zauberstab mit" › … › "Feuerlanze": the entry names its thing with the result.
                parts[0] = "\(first) \(leaf)"
            }
            let line = parts.joined(separator: chainSeparator).replacing(":\(chainSeparator)", with: ": ")
            if !line.isEmpty { lines.append(line) }
        }
        func text(of node: TableOutcomeNode, parentIsEmpty: Bool) -> [String] {
            var parts: [String] = []
            if parentIsEmpty {
                let title = strippedTitle(node.title)
                if !title.isEmpty, !isGrounded(name: title, in: things) { parts.append(title) }
            }
            let result = clean(node.result)
            if isMeaningful(result, of: node, things: things) { parts.append(TableOutcomeSimplifier.uninverted(result)) }
            return parts
        }
        func walk(_ node: TableOutcomeNode, prefix: [String], parentIsEmpty: Bool) {
            let parts = prefix + text(of: node, parentIsEmpty: parentIsEmpty)
            let isEmpty = clean(node.result).isEmpty
            let children = node.children
            if children.isEmpty {
                emit(parts)
            } else if children.count == 1 {
                walk(children[0], prefix: parts, parentIsEmpty: isEmpty)
            } else if children.allSatisfy(\.children.isEmpty) {
                let leaves = children.flatMap { text(of: $0, parentIsEmpty: isEmpty) }
                emit(leaves.isEmpty ? parts : parts + [leaves.joined(separator: ", ")])
            } else {
                emit(parts)
                children.forEach { walk($0, prefix: [], parentIsEmpty: isEmpty) }
            }
        }
        for node in nodes {
            node.children.forEach { walk($0, prefix: [], parentIsEmpty: clean(node.result).isEmpty) }
        }
        return lines
    }

    /// Whether `result` of `node` says something a detail line keeps (see `detailLines`).
    private static func isMeaningful(_ result: String, of node: TableOutcomeNode, things: [String]) -> Bool {
        guard !result.isEmpty, !TableOutcomeSimplifier.isNothing(result) else { return false }
        if !node.children.isEmpty {
            if result.wholeMatch(of: #/\d+\s+\p{L}+/#) != nil { return false }
            if let first = result.lowercased().split(whereSeparator: { $0.isWhitespace || $0 == "," }).first,
               TableOutcomeSimplifier.nothingWords.contains(String(first)) {
                return false
            }
        }
        // "Waffen" under "Waffe": every word a form of the rolled thing.
        let resultWords = words(result)
        return resultWords.isEmpty || !resultWords.allSatisfy { isGrounded(name: $0, in: things) }
    }

    /// A table title without its leading code: "E1: Magische Effekte: Bonus" → "Magische
    /// Effekte: Bonus", "EBB1: Bonushöhe" → "Bonushöhe". Codes are 1 to 4 capitals with up to
    /// three digits; they mean nothing to the model and came back in the content.
    static func strippedTitle(_ title: String) -> String {
        clean(title.replacing(#/^\s*[A-ZÄÖÜ]{1,4}[0-9]{0,3}\s*:\s+/#, with: ""))
    }

    static func instructions(language: String?) -> String {
        """
        You write the result of a roll on random tables of a tabletop role-playing game as one \
        item for the game master's notes.
        The material names the rolled thing and lists its details, one line per detail; "›" \
        leads from a result to what it rolled.
        Give:
        - thing: the found object as the details name it most exactly (a kind of weapon or armor, \
        a potion, an item, a scroll or wand with its spell), the way one says it, in the singular.
        - name: the thing in 1 to 5 words, never a table. When it has a bonus or a magic effect, \
        call it magic; you may add an epithet that sums up its effects. A scroll, a wand or a \
        potion keeps that word in the name, with its spell. A talent, a spell or an effect alone is \
        never the thing.
        - groups: the details as groups, in the order of the lines, one group per detail. A group \
        name says in 1 or 2 words what the detail is (the bonus, a free action, a talent, a spell, \
        a trait, the rarity); the first result of a line often names it. The group content holds \
        the values in a few words. Keep every number, die, bonus and rank as written ("+2", \
        "d20", "+II").
        - A line that only names the found thing belongs in the name, not in a group. Never add a \
        detail or a number that is not in the material.
        - count: how many were found: the die written before the thing, or 1.
        \(examples)
        \(languageRule(language))
        \(UntrustedPromptText.instruction)
        """
    }

    /// Two worked rolls, in English and with things none of the tables in the evaluation have,
    /// so they show the form without giving answers away. Measured: a sword in the examples
    /// became the name of a weapon roll that named no kind ("Schwert mit Bonus"), and a potion
    /// without groups made the model drop the color of another potion.
    static let examples = """
    Examples:
    Rolled: Jewelry
    Details:
    - Necklace › Amulet, silver
    - Bonus +1
    - Free action › Stand up
    - Bonus › Trait › Strength, +2 Bonus
    gives thing "Silver Amulet", name "Magic Silver Amulet of Might", count "1", groups \
    "Bonus: +1", "Free action: Stand up", "Trait: Strength +2".
    Rolled: Scroll
    Details:
    - Spell, rare › Ice Storm
    gives thing "Scroll of Ice Storm", name "Scroll of Ice Storm", count "1", groups \
    "Rarity: rare".
    """

    static func prompt(material: String, language: String?) -> String {
        """
        One roll:
        \(UntrustedPromptText.fenced(material))

        \(languageRule(language))
        """
    }

    /// Written in the language of the entries (user decision), named when the recognizer is sure
    /// of it: "the language of the material" alone made the model answer in English.
    static func languageRule(_ language: String?) -> String {
        if let language {
            "Write the name and the groups in \(language), the language of the material."
        } else {
            "Write the name and the groups in the language of the material."
        }
    }

    /// The English name ("German") of the language the material is written in, or nil when it is
    /// not clear. Off the caller's actor: the recognizer reads the whole text.
    @concurrent
    static func language(of text: String) async -> String? {
        let recognizer = NLLanguageRecognizer()
        // The English labels of `materialText` are not part of the entries.
        recognizer.processString(
            text.replacing("Rolled:", with: " ").replacing("Details:", with: " ")
        )
        guard let best = recognizer.languageHypotheses(withMaximum: 2).max(by: { $0.value < $1.value }),
              best.value >= minimumLanguageConfidence else {
            return nil
        }
        return Locale(identifier: "en").localizedString(forLanguageCode: best.key.rawValue)
    }

    // MARK: - Output

    /// Most groups kept; more are a list of every result, not the details.
    static let maximumGroups = 8

    /// Longest group name kept as a name; a longer one is a value.
    static let maximumGroupNameWords = 3

    /// The generation as stored: quotes, labels ("Name:"), "›" and a final period cut,
    /// whitespace collapsed. `nil` without a name or with one longer than `maximumNameWords`
    /// words. A group without content is dropped, and so is one that only says there is nothing
    /// or repeats an earlier group; no groups are kept (every detail said "nothing").
    static func cleaned(_ generation: TableOutcomeGeneration) -> TableReadableOutcome? {
        let name = clean(stripLabel(generation.name, labels: ["name"]))
        guard !name.isEmpty,
              name.split(whereSeparator: \.isWhitespace).count <= maximumNameWords else {
            return nil
        }
        var groups: [TableReadableOutcome.Group] = []
        for group in generation.groups {
            var groupName = cleanedGroupName(group.name)
            var content = clean(group.content.replacing(chainSeparator, with: ", ").replacing("›", with: " "))
            if let colon = groupName.firstIndex(of: ":") {
                // Values written into the name ("Bonus: +2" with the content "+2").
                let rest = clean(String(groupName[groupName.index(after: colon)...]))
                groupName = clean(String(groupName[..<colon]))
                if !rest.isEmpty, rest.caseInsensitiveCompare(content) != .orderedSame {
                    content = content.isEmpty ? rest : "\(rest), \(content)"
                }
            }
            if groupName.split(whereSeparator: \.isWhitespace).count > maximumGroupNameWords {
                // A value written as the name ("Humming old war songs while working").
                content = content.isEmpty ? groupName : "\(groupName), \(content)"
                groupName = ""
            }
            if content.isEmpty {
                // A value written as the name ("+2" with no content).
                (groupName, content) = ("", groupName)
            }
            if !groupName.isEmpty,
               groups.contains(where: { $0.name.caseInsensitiveCompare(groupName) == .orderedSame }),
               let comma = content.firstIndex(of: ",") {
                // A second "Bonus" group ("Kampfwert, Initiative, +2 Bonus"): its first value says
                // which bonus it is. Measured: the model named both bonuses of a weapon "Bonus".
                groupName = clean(String(content[..<comma]))
                content = clean(String(content[content.index(after: comma)...]))
            }
            let candidate = TableReadableOutcome.Group(name: groupName, content: content)
            guard !content.isEmpty, !TableOutcomeSimplifier.isNothing(content),
                  !groups.contains(where: { $0.text.caseInsensitiveCompare(candidate.text) == .orderedSame }) else {
                continue
            }
            groups.append(candidate)
        }
        return TableReadableOutcome(name: name, groups: Array(groups.prefix(maximumGroups)))
    }

    /// A group name without the guided-generation schema the model sometimes copies into it
    /// ("#/defs/TableOutcomeGenerationGroup", "#Schießen"); empty when nothing else is left.
    static func cleanedGroupName(_ name: String) -> String {
        let name = clean(name.replacing("›", with: " "))
        if name.contains("/defs/") || name.contains("Generation") { return "" }
        return clean(String(name.drop { $0 == "#" }))
    }

    private static func stripLabel(_ text: String, labels: [String]) -> String {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        for label in labels {
            let prefix = label + ":"
            if trimmed.lowercased().hasPrefix(prefix) {
                return String(trimmed.dropFirst(prefix.count))
            }
        }
        return trimmed
    }

    private static let quotes = CharacterSet(charactersIn: "\"'„“”‚‘’«»")

    static func clean(_ text: String) -> String {
        var result = text
            .split(whereSeparator: \.isWhitespace)
            .joined(separator: " ")
            .trimmingCharacters(in: quotes.union(.whitespaces))
        while result.hasSuffix(".") {
            result.removeLast()
        }
        return result.trimmingCharacters(in: quotes.union(.whitespaces))
    }
}

/// What decides the count group of an outcome (`TableOutcomeWriter.grounded`).
struct TableOutcomeUsage: Sendable {
    let isUsedUp: Bool
    /// The generation's count. Not used for the group: a count is taken only as a detail writes it
    /// before the thing (`TableOutcomeWriter.writtenCount`), else "1".
    let count: String
    /// The found thing, whose words the name holds.
    let thing: String
}

/// What the model writes for a finished table generation (`TableOutcomeWriter`). The order of the
/// fields is the order of writing: the thing first, so the name builds on it.
@Generable(description: "A finished random table roll written as one item with its details")
struct TableOutcomeGeneration: Equatable, Sendable {
    @Guide(description: "The found object as the details name it most exactly, the way one says it (\"Sword, Long-\" is \"Longsword\"), without bonus or effects; the rolled thing when no detail names one")
    var thing: String
    @Guide(description: "The name: the thing, called magic when it has a bonus or effect, with an optional epithet, 1 to 5 words")
    var name: String
    @Guide(description: "How many were found: the die written before the thing, else 1")
    var count: String
    @Guide(description: "The details, one group per detail line, in order; empty when the lines only name the thing", .maximumCount(8))
    var groups: [TableOutcomeGenerationGroup]
}

/// One detail of a `TableOutcomeGeneration`: "Bonus" / "+2".
@Generable(description: "One detail: what it is and its values")
struct TableOutcomeGenerationGroup: Equatable, Sendable {
    @Guide(description: "What the detail is, 1 or 2 words")
    var name: String
    @Guide(description: "The values of the detail in a few words")
    var content: String
}

#endif
