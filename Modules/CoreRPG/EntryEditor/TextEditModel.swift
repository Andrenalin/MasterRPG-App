// @copyright André Trettin

import Foundation
import SwiftUI

@MainActor @Observable public final class TextEditModel {
    public init(linkRegisterController: LinkRegisterController?) {
        self.linkRegisterController = linkRegisterController
    }
    
    let linkRegisterController: LinkRegisterController?
    var source: ItemRowModel = ItemRowModel(itemId: UUID(), typeId: .none)
    
    public var name: String = ""
    public var text: String = ""
    /// Whether the editor types into `text` directly (tvOS, which has no attributed text
    /// editor): `attributedText` is then stale and must not overwrite it. See CODE_AUDIT_30 §5.12.
#if os(tvOS)
    public var isPlainTextSource = true
#else
    public var isPlainTextSource = false
#endif
    
    public var attributedName: AttributedString = AttributedString("")
    public var attributedText: AttributedString = AttributedString("")
    
    var nameLinks: [LinkRegisterModel] = []
    var links: [LinkRegisterModel] = []
    private var nameUpdateTask: Task<Void, Never>?
    private var updateTask: Task<Void, Never>?
    
    // Performance: Cache the last processed text to avoid redundant AttributedString creation
    private var lastProcessedName: String = ""
    private var lastProcessedText: String = ""

    /// The stored entry's name and text as this editor last took them: the editor is dirty while
    /// what the user typed differs. See CODE_AUDIT_Edit_Save §8.1.
    @ObservationIgnored private var storedName: String = ""
    @ObservationIgnored private var storedText: String = ""

    /// Whether the user typed something the stored entry does not have yet.
    var isDirty: Bool { name != storedName || text != storedText }

    /// Takes what is in the editor fields into `name` and `text`, as a save does first, and
    /// tells whether it differs from the stored entry. The entry editor asks before a tap
    /// outside closes it with such changes. See CODE_AUDIT_30 §5.46.
    func hasUnsavedChanges() -> Bool {
        resetNameText()
        resetText()
        return isDirty
    }
    
    public func reset(text: String, source: ItemRowModel) {
        // Cancel any pending updates
        updateTask?.cancel()
        
        self.source = source
        self.text = text
        storedText = text
        lastProcessedText = ""
        
        resetAttributedText()
    }
    
    /// Replaces the text as one step on `undoManager`: undo puts the previous text back, redo the
    /// new one again. `didChange` mirrors every change into what else holds the text (the quick
    /// editor's input). A bulk rewrite such as Quick Link could only be dropped by cancelling the
    /// whole editor before. See CODE_AUDIT_Since_3.0.1 §5.9.
    public func replaceText(
        _ newText: String,
        source: ItemRowModel,
        undoManager: UndoManager?,
        actionName: String,
        didChange: @escaping @MainActor (String) -> Void
    ) {
        let previous = text
        reset(text: newText, source: source)
        didChange(newText)
        guard let undoManager else { return }
        undoManager.registerUndo(withTarget: self) { [weak undoManager] model in
            model.replaceText(previous, source: source, undoManager: undoManager, actionName: actionName, didChange: didChange)
        }
        undoManager.setActionName(actionName)
    }

    func reset(entry: any EntryDataAccessible, source: ItemRowModel) {
        // Cancel any pending updates
        nameUpdateTask?.cancel()
        updateTask?.cancel()
        
        self.source = source
        name = entry.name
        text = entry.content
        storedName = entry.name
        storedText = entry.content
        lastProcessedName = ""
        lastProcessedText = ""
        
        resetAttributedName()
        resetAttributedText()
    }

    /// Takes the stored entry after it changed. Another entry, or an unchanged editor, shows the
    /// stored value. While the user is typing, a change from elsewhere (a sync merge, a game
    /// update, a menu Undo) no longer replaces the typing and cancels its save: the typing stays
    /// and is what the editor saves. See CODE_AUDIT_Edit_Save §8.1.
    /// Records that the editor's current name and text were just written to the entry, by a
    /// path other than the editor's own save (a link drop saves the typing first). Without it the
    /// next `sync` kept the editor dirty, showed the text without the dropped link, and the next
    /// Save wrote that text and deleted the link. See CODE_AUDIT_31 §5.12.
    func markSaved() {
        storedName = name
        storedText = text
    }

    /// Writes unsaved typing to the entry of `source`, without closing the editor.
    func storeTyping(with editController: any EntryDataEditable) {
        guard let entryId = source.entryId, hasUnsavedChanges() else { return }
        editController.update(itemId: source.itemId, entryId: entryId, name: name, content: text, forceSave: true)
        markSaved()
    }

    func sync(entry: any EntryDataAccessible, source: ItemRowModel) {
        guard source == self.source else {
            reset(entry: entry, source: source)
            return
        }
        guard entry.name != name || entry.content != text else {
            // The editor's own save arrived: in step again.
            storedName = entry.name
            storedText = entry.content
            return
        }
        guard isDirty else {
            reset(entry: entry, source: source)
            return
        }
        storedName = entry.name
        storedText = entry.content
    }

    public func resetAttributedName() {
        guard name != lastProcessedName else { return }
        lastProcessedName = name

        let result = attributedText(from: name)
        nameLinks = result.links
        attributedName = result.text
    }
    
    public func resetAttributedText() {
        // Performance: Skip processing if text hasn't changed
        guard text != lastProcessedText else { return }
        lastProcessedText = text

        let result = attributedText(from: text)
        links = result.links
        attributedText = result.text
    }

    public func resetNameText() {
        name <=> plainText(from: attributedName, links: nameLinks)
        lastProcessedName = ""
    }
    
    public func resetText() {
        // Typed text is the source where the plain text is edited (tvOS). See CODE_AUDIT_30 §5.12.
        if !isPlainTextSource {
            text <=> plainText(from: attributedText, links: links)
        }
        lastProcessedText = ""
    }

    public func updateNameLinks() {
        nameUpdateTask?.cancel()

        nameUpdateTask = delayedTask(.settleDelay) { [self] in
            guard linkRegisterController != nil else {
                name = String(attributedName.characters)
                return
            }

            resetNameText()
            resetAttributedName()
        }
    }

    public func updateLinks() {
        // Cancel previous update task to avoid redundant work
        updateTask?.cancel()

        // Debounce updates to avoid excessive AttributedString recalculation
        updateTask = delayedTask(.settleDelay) { [self] in
            settleLinks()
        }
    }

    /// Brings `text` up to the typing now instead of after the `updateLinks()` debounce. An
    /// action that reads `text` right after a keystroke (Apply, Quick Link, Remove Line Breaks)
    /// used the text from before it. See CODE_AUDIT_31 §5.45.
    public func flushPendingText() {
        updateTask?.cancel()
        updateTask = nil
        settleLinks()
    }

    /// Parses the links again when the words changed. A selection change, or an attribute-only
    /// write by the editor (it hands the text back with the colors it applied), leaves the words
    /// as they were. Rebuilding then replaces the editor's text with an unstyled copy that is
    /// styled again, which flickers the links.
    func settleLinks() {
        guard linkRegisterController != nil else { return }
        guard lastProcessedText != text || plainText(from: attributedText, links: links) != text else { return }

        resetText()
        resetAttributedText()
    }

    private func attributedText(from value: String) -> (text: AttributedString, links: [LinkRegisterModel]) {
        guard let linkRegisterController else {
            return (AttributedString(value), [])
        }

        // Identical links (typically written with the same number, as in the quick editor) are
        // numbered by position first, so each one is found at its own place below.
        var numberedValue = value
        _ = LinkReplaceController.linksRepair(for: &numberedValue)

        var attributedValue = AttributedString(numberedValue)
        let parsedLinks = linkRegisterController.linkRegisterModel(in: numberedValue, for: source)

        var occurrences = MarkDownOccurrences(text: numberedValue)
        let sortedLinks = parsedLinks.compactMap {
            link -> (range: Range<AttributedString.Index>, link: LinkRegisterModel)? in
            guard let markDown = link.markDown,
                  let stringRange = occurrences.next(markDown),
                  let range = Range(stringRange, in: attributedValue) else {
                return nil
            }
            return (range, link)
        }
        .sorted { $0.range.lowerBound > $1.range.lowerBound }

        for item in sortedLinks {
            var linkedText = AttributedString(item.link.name)
            linkedText[keyPath: \.linkContent] = item.link.id
            attributedValue.replaceSubrange(item.range, with: linkedText)
        }

        return (attributedValue, parsedLinks)
    }

    private func plainText(
        from attributedValue: AttributedString,
        links: [LinkRegisterModel]
    ) -> String {
        var result = ""

        for run in attributedValue.runs {
            let substring = String(attributedValue[run.range].characters)
            guard let linkId = run.linkContent else {
                result.append(substring)
                continue
            }
            let link = links.first { $0.id == linkId }
                ?? linkRegisterController?.linkRegisterModel(linkId: linkId)
            guard let link else {
                result.append(substring)
                continue
            }
            result.append(link.markDown ?? link.urlMarkDown)
        }

        return result
    }
}
