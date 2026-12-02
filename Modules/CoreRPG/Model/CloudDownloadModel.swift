// @copyright André Trettin

import Foundation
import Observation

/// The state of the download sheet: scan, show what is not on this device, get what the user
/// left selected.
@MainActor @Observable
final class CloudDownloadModel {
    enum Phase: Equatable {
        case scanning
        case found(CloudDownloadPlan)
        case nothingFound
        /// The module keeps no files.
        case unavailable
        case downloading(completed: Int, total: Int)
        case finished(CloudDownloadSummary)
        case busy
    }

    private(set) var phase: Phase = .scanning {
        didSet { refreshSelectedPlan() }
    }

    /// What the user took out. Everything is selected by default, so only the exceptions are kept.
    private(set) var deselected: Set<UUID> = [] {
        didSet { refreshSelectedPlan() }
    }

    /// What happens to each linked remote file; `.download` for an item that is not in here.
    private(set) var urlActions: [UUID: CloudDownloadAction] = [:]

    func action(for id: UUID) -> CloudDownloadAction {
        urlActions[id] ?? .download
    }

    func setAction(_ action: CloudDownloadAction, for id: UUID) {
        urlActions[id] = action
    }

    /// Gives every linked remote file the same action.
    func setAllUrlActions(_ action: CloudDownloadAction) {
        guard case .found(let plan) = phase else { return }
        urlActions = Dictionary(uniqueKeysWithValues: plan.urlFiles.map { ($0.id, action) })
    }

    /// Whether Download changes anything that cannot be undone: a file saved in iCloud in place
    /// of its URL.
    var replacesUrls: Bool {
        guard let plan = selectedPlan else { return false }
        return plan.urlFiles.contains { action(for: $0.id) == .replace }
    }

    /// The plan as it will be applied, kept up to date when the selection changes.
    private(set) var selectedPlan: CloudDownloadPlan?

    private func refreshSelectedPlan() {
        guard case .found(let plan) = phase else {
            selectedPlan = nil
            return
        }
        selectedPlan = plan.restricted(toDeselected: deselected)
    }

    func scan(with controller: CloudDownloadController) async {
        guard controller.isAvailable else {
            phase = .unavailable
            return
        }
        phase = .scanning
        deselected = []
        urlActions = [:]
        guard let plan = await controller.scan() else { return }
        phase = plan.isEmpty ? .nothingFound : .found(plan)
    }

    func isSelected(_ id: UUID) -> Bool {
        !deselected.contains(id)
    }

    func toggle(_ id: UUID) {
        if !deselected.insert(id).inserted {
            deselected.remove(id)
        }
    }

    /// Selects or deselects every entry of one section.
    func setSelected(_ isSelected: Bool, for ids: [UUID]) {
        if isSelected {
            deselected.subtract(ids)
        } else {
            deselected.formUnion(ids)
        }
    }

    func areAllSelected(_ ids: [UUID]) -> Bool {
        ids.allSatisfy { !deselected.contains($0) }
    }

    /// Whether Download has anything to get.
    var hasSelection: Bool {
        guard let plan = selectedPlan else { return false }
        if !plan.cloudFiles.isEmpty { return true }
        // A URL file changes only when its action has something to do; the others are skipped.
        return plan.urlFiles.contains { $0.isEffective(action(for: $0.id)) }
    }

    func download(with controller: CloudDownloadController) async {
        guard let plan = selectedPlan, hasSelection else { return }
        let total = plan.cloudFiles.count + plan.urlFiles.count
        phase = .downloading(completed: 0, total: total)
        let outcome = await controller.apply(plan, actions: urlActions) { [weak self] completed in
            self?.phase = .downloading(completed: completed, total: total)
        }
        switch outcome {
        case .finished(let summary):
            phase = .finished(summary)
        case .busy:
            phase = .busy
        }
    }
}
