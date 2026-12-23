// @copyright André Trettin

#if !os(tvOS)

import CoreRPG
import SwiftUI

struct TextSummaryUpdateView: View {
    let content: TableSummaryAnalysis
    @Binding var selectedProperties: TextSummaryPropertySelection
    /// The room around a tag in its capsule; grows with the text size.
    @ScaledMetric private var tagSpacing: CGFloat = 8
    @ScaledMetric private var tagInsetHorizontal: CGFloat = 12
    @ScaledMetric private var tagInsetVertical: CGFloat = 6

    var body: some View {
        Form {
            Section {
                // One whole sentence: a module name put into it is wrong in languages that capitalize or inflect it.
                Text("Select which extracted values to apply.", bundle: .module)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }

            Section {
                Toggle(isOn: $selectedProperties.applyTitle) {
                    Text(verbatim: content.title)
                        .font(.body)
                }
            } header: {
                Text("Title", bundle: .module)
            }

            Section {
                Toggle(isOn: $selectedProperties.applyDescription) {
                    Text(verbatim: content.description)
                        .font(.body)
                        .lineLimit(3)
                }
            } header: {
                Text("Description", bundle: .module)
            }

            if !content.tags.isEmpty {
                Section {
                    Toggle(isOn: $selectedProperties.applyTags) {
                        FlowLayout(spacing: tagSpacing) {
                            ForEach(content.tags.occurrenceKeyed()) { keyed in
                                let tag = keyed.element
                                Text(verbatim: tag)
                                    .font(.caption)
                                    .padding(.horizontal, tagInsetHorizontal)
                                    .padding(.vertical, tagInsetVertical)
                                    .background(Color.accentColor.opacity(0.2))
                                    .clipShape(.capsule)
                            }
                        }
                    }
                } header: {
                    Text("Tags", bundle: .module)
                }
            }
        }
#if os(macOS)
        .formStyle(.grouped)
#endif
    }
}

#Preview {
    @Previewable @State var selectedProperties = TextSummaryPropertySelection()

    TextSummaryUpdateView(
        content: TableSummaryAnalysis(
            title: "Forgotten Shrine Encounters",
            description: "Potential discoveries and dangers within an ancient shrine.",
            tags: ["ruins", "mystery"]
        ),
        selectedProperties: $selectedProperties
    )
}

#endif
