// @copyright André Trettin

import CoreRPG
import Foundation
import os.log

extension TableGenerationController {
    /// Whether finished generations get a readable name and content on this device.
    @MainActor
    var canWriteReadableOutcome: Bool {
        outcomeWriter?.isAvailable == true
    }

    /// Writes the readable name and content of the current decisions once the generation is fully
    /// decided with at least two picks. A simple roll (`TableOutcomeSimplifier`) is written in
    /// code: its thing linked with "1" at once; with a bonus `outcomeWriter` only adds "magic"
    /// to the name ("Magischer [Hammer](…)" / "+1"), and without Apple Intelligence it reads
    /// "[Hammer](…)" / "magisch +1". Any other roll is written by `outcomeWriter`.
    ///
    /// The panel runs it in `.task(id: model.readableOutcomeKey)`, so a new decision cancels a
    /// running write and starts the next one. A result arriving for decisions that changed
    /// meanwhile is dropped. A failure keeps the plain outcome (or the simple one) and is
    /// recorded, so the same decisions are not written again; a cancellation records nothing.
    @MainActor
    func writeReadableOutcome(model: TableGenerationModel) async {
        guard let key = model.readableOutcomeKey,
              model.readableOutcomeRecord?.key != key else { return }
        let nodes = model.readableOutcomeNodes
        let simple = TableOutcomeSimplifier.simpleOutcome(nodes)
        let writer = outcomeWriter.flatMap { $0.isAvailable ? $0 : nil }
        if let simple, simple.bonus == nil || writer == nil {
            model.readableOutcomeRecord = TableGenerationReadableOutcomeRecord(
                key: key, outcome: simple.readableOutcome(), isWrittenByModel: false
            )
            return
        }
        guard let writer else { return }
        let tableName = model.root.tableName.withoutLink()

        model.readableOutcomeWritingKey = key
        defer {
            if model.readableOutcomeWritingKey == key {
                model.readableOutcomeWritingKey = nil
            }
        }
        let outcome: TableReadableOutcome?
        var isWrittenByModel = true
        do {
            if let simple {
                let magicName = try await writer.magicName(of: simple.thing)
                isWrittenByModel = magicName != nil
                outcome = simple.readableOutcome(magicName: magicName)
            } else {
                outcome = try await writer.readableOutcome(tableName: tableName, nodes: nodes)
            }
        } catch {
            guard !(error is CancellationError), !Task.isCancelled else { return }
            Logger.generatorRPG.notice("Table outcome writing failed, keeping the plain outcome: \(error.localizedDescription, privacy: .private)")
            outcome = simple?.readableOutcome()
            isWrittenByModel = false
        }
        guard !Task.isCancelled, model.readableOutcomeKey == key else { return }
        model.readableOutcomeRecord = TableGenerationReadableOutcomeRecord(
            key: key, outcome: outcome, isWrittenByModel: isWrittenByModel
        )
    }
}
