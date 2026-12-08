// @copyright André Trettin

import CoreRPG
import SwiftUI

/// Previews the generated outcome. While choices are still being made it's
/// a compact single line (sized like `EntryNameEditor`'s row); once every
/// table is fully decided it expands to show the full text — editing itself
/// happens through the sheet editor opened via `TableGenerationEditAsSheetButton`
/// (see `TableGenerationPanelView`), not inline here.
struct TableGenerationResultView: View {
    let model: TableGenerationModel

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Group {
            if model.isFullyDecided {
                TableGenerationExpandedOutcomeView(model: model)
            } else {
                TableGenerationCompactOutcomeView(model: model)
            }
        }
        .animation(reduceMotion ? nil : .smooth, value: model.isFullyDecided)
    }
}

private struct TableGenerationCompactOutcomeView: View {
    let model: TableGenerationModel

    @Environment(\.appTheme) private var theme

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "wand.and.stars")
                .foregroundStyle(theme.tint(for: .table))

            Text(model.currentOutcome ?? "")
                .bold()
                .lineLimit(1)
                // Keep the most recently added choice (at the end of the
                // string) visible rather than the first one.
                .truncationMode(.head)

            Spacer()
        }
        .frame(minHeight: TableGenerationLayout.minTouchTargetHeight)
        .padding(.horizontal, 12)
        .background(
            theme.tint(for: .table).opacity(0.18),
            in: .rect(cornerRadius: TableGenerationLayout.cardRadius, style: .continuous)
        )
        .accessibilityElement(children: .combine)
        .accessibilityLabel(
            Text("Outcome: \(model.currentOutcome ?? "")", bundle: .module)
        )
    }
}

private struct TableGenerationExpandedOutcomeView: View {
    let model: TableGenerationModel

    @Environment(\.appTheme) private var theme

    var body: some View {
        // A text edited in the sheet wins; then the written name and content; then the plain text.
        let readable = model.editedOutcome == nil ? model.readableOutcome : nil
        VStack(alignment: .leading, spacing: 4) {
            Label {
                Text("Outcome", bundle: .module)
            } icon: {
                Image(systemName: readable != nil && model.isReadableOutcomeWrittenByModel ? "apple.intelligence" : "wand.and.stars")
            }
            .font(.caption)
            .foregroundStyle(.secondary)

            if let readable {
                TableGenerationReadableOutcomeView(outcome: readable)
            } else {
                Text(model.editedOutcome ?? model.currentOutcome ?? "")
                    .frame(maxWidth: .infinity, alignment: .leading)
            }

            if model.isWritingReadableOutcome {
                TableGenerationWritingOutcomeView()
            }
        }
        .padding(12)
        .background(
            theme.tint(for: .table).opacity(0.18),
            in: .rect(cornerRadius: TableGenerationLayout.cardRadius, style: .continuous)
        )
    }
}

/// The readable outcome: the name of what was generated, its detail groups below, one per line.
/// The name may link the rolled entry ("[Allheilungstrank](RPG://TABLES/…)").
private struct TableGenerationReadableOutcomeView: View {
    let outcome: TableReadableOutcome

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(outcome.name.markDown())
                .font(.headline)
            ForEach(Array(outcome.groups.enumerated()), id: \.offset) { _, group in
                TableGenerationReadableGroupView(group: group)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

/// One detail group of a written outcome: "**Bonus:** +2".
private struct TableGenerationReadableGroupView: View {
    let group: TableReadableOutcome.Group

    var body: some View {
        Text(TableGenerationOutcomeText.attributedText(for: group))
    }
}

/// Shown under the plain outcome while Apple Intelligence writes the readable one.
private struct TableGenerationWritingOutcomeView: View {
    var body: some View {
        HStack(spacing: 6) {
            ProgressView()
                .controlSize(.small)
            Text("Writing a readable result…", bundle: .module)
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .accessibilityElement(children: .combine)
    }
}

#Preview("Compact — partial choice", traits: .mockData) {
    // Multi-select table: only the linked entry is decided so far, the
    // rest are still undecided — not fully decided yet, stays compact.
    TableGenerationResultView(model: .previewNested)
        .padding()
}

#Preview("Expanded — single-select resolved", traits: .mockData) {
    // A single-select (dice) table only ever has one decision to make, so
    // picking it is immediately "fully decided".
    TableGenerationResultView(model: .previewResolved)
        .padding()
}

#Preview("Expanded — multi-select fully decided", traits: .mockData) {
    TableGenerationResultView(model: .previewFullyDecided)
        .padding()
}

#Preview("Expanded — written by Apple Intelligence", traits: .mockData) {
    TableGenerationResultView(model: .previewReadable)
        .padding()
}

#Preview("Expanded — writing", traits: .mockData) {
    @Previewable @State var model: TableGenerationModel = {
        let model = TableGenerationModel.previewFullyDecided
        model.readableOutcomeWritingKey = model.readableOutcomeKey
        return model
    }()
    TableGenerationResultView(model: model)
        .padding()
}
