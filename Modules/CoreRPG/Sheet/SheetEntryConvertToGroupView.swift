// @copyright André Trettin

import SwiftUI

struct SheetEntryConvertToGroupView: View {
    let rootModel: SheetRootModel?
    let source: ItemRowModel
    
    var body: some View {
        if let rootModel {
            SheetEntryConvertToGroupModalView(rootModel: rootModel, source: source)
        }
    }
}


struct SheetEntryConvertToGroupModalView: View {
    /// No "already a group" step: nothing ever set it, and its view showed a "Not yet found"
    /// placeholder instead of the entry's name. See CODE_AUDIT_30 §8.4.
    enum Step {
        case choosing([FolderRepresentable])
        case result(name: String, description: String)
    }

    let rootModel: SheetRootModel
    let source: ItemRowModel

    @State private var step: Step
    @State private var isConverting = false
    
    @Environment(\.navigator) private var navigator

    init(rootModel: SheetRootModel, source: ItemRowModel) {
        self.rootModel = rootModel
        self.source = source
                
        self._step = State(initialValue: .choosing(rootModel.convertibleGroupCandidates(source: source)))
    }

    var body: some View {
        ManagedNavigationStack(name: "Convert2Group") {
            SheetEntryConvertToGroupContentView(step: step, isConverting: isConverting, convert: convert)
                .navigationTitle(Text("Convert to Group", bundle: .module))
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button {
                            navigator.back()
                        } label: {
                            Text("Close", bundle: .module)
                        }
                    }
                }
        }
        .frame(minWidth: 280, minHeight: 240)
        .task {
            if case .choosing(let candidates) = step, candidates.isEmpty {
                await convert(existingItemId: nil)
            }
        }
    }

    @MainActor private func convert(existingItemId: UUID?) async {
        // A double tap started two conversions before the list was replaced by the progress
        // view. The flag is set before the first suspension, so the second task sees it.
        // See CODE_AUDIT_31 §5.45.
        guard !isConverting, case .choosing = step else { return }
        isConverting = true
        defer { isConverting = false }
        guard let group = await rootModel.convertEntryToGroup(source: source, existingItemId: existingItemId) else {
            navigator.back()
            return
        }
        step = .result(name: group.name, description: group.description)
    }
}

// MARK: - Extracted subviews (CODE_AUDIT §8.2)

private struct SheetEntryConvertToGroupContentView: View {
    let step: SheetEntryConvertToGroupModalView.Step
    let isConverting: Bool
    let convert: (UUID?) async -> Void

    @Environment(\.navigator) private var navigator

    var body: some View {
        switch step {
        case .choosing(let candidates):
            if isConverting {
                ProgressView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                choosingView(candidates: candidates)
            }
        case .result(let name, let description):
            resultView(name: name, description: description)
        }
    }

    private func choosingView(candidates: [FolderRepresentable]) -> some View {
        List {
            if !candidates.isEmpty {
                Section {
                    ForEach(candidates) { candidate in
                        Button {
                            Task { await convert(candidate.id) }
                        } label: {
                            Label {
                                Text(candidate.name)
                            } icon: {
                                Image(systemName: "link")
                            }
                        }
                    }
                } header: {
                    Text("Use an existing link as the group", bundle: .module)
                }
            }
            Section {
                Button {
                    Task { await convert(nil) }
                } label: {
                    Label {
                        Text("Create New Group", bundle: .module)
                    } icon: {
                        Image(systemName: "plus.square.fill.on.square.fill")
                    }
                }
            }
        }
    }

    private func resultView(name: String, description: String) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Converted to group.", bundle: .module)
                .font(.headline)
            LabeledContent {
                Text(name)
            } label: {
                Text("Name", bundle: .module)
            }
            LabeledContent {
                Text(description)
            } label: {
                Text("Description", bundle: .module)
            }
            Spacer()
            Button {
                navigator.back()
            } label: {
                Text("Done", bundle: .module)
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
        }
        .padding()
    }
}

#Preview("Convert to Group") {
    SheetEntryConvertToGroupModalView(
        rootModel: .fake,
        source: ItemRowModel(itemId: UUID(), entryId: UUID(), typeId: .adventure)
    )
}
