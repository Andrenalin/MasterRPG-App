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

    /// Writes the readable name and content of the current decisions with `outcomeWriter` (Apple
    /// Intelligence) once the generation is fully decided with at least two picks. The panel runs
    /// it in `.task(id: model.readableOutcomeKey)`, so a new decision cancels a running write and
    /// starts the next one. A result arriving for decisions that changed meanwhile is dropped. A
    /// failure keeps the plain outcome and is recorded, so the same decisions are not written
    /// again; a cancellation records nothing.
    @MainActor
    func writeReadableOutcome(model: TableGenerationModel) async {
        guard let outcomeWriter, outcomeWriter.isAvailable,
              let key = model.readableOutcomeKey,
              model.readableOutcomeRecord?.key != key else { return }
        let nodes = model.readableOutcomeNodes
        let tableName = model.root.tableName.withoutLink()

        model.readableOutcomeWritingKey = key
        defer {
            if model.readableOutcomeWritingKey == key {
                model.readableOutcomeWritingKey = nil
            }
        }
        let outcome: TableReadableOutcome?
        do {
            outcome = try await outcomeWriter.readableOutcome(tableName: tableName, nodes: nodes)
        } catch {
            guard !(error is CancellationError), !Task.isCancelled else { return }
            Logger.generatorRPG.notice("Table outcome writing failed, keeping the plain outcome: \(error.localizedDescription, privacy: .public)")
            outcome = nil
        }
        guard !Task.isCancelled, model.readableOutcomeKey == key else { return }
        model.readableOutcomeRecord = TableGenerationReadableOutcomeRecord(key: key, outcome: outcome)
    }
}
