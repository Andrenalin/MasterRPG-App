// @copyright André Trettin

import SwiftUI

/// Lists the files of the module's items that are not on this device: files in iCloud that are
/// not downloaded, and linked remote files that are not cached. The user deselects what should
/// stay as it is, and may save the remote files in iCloud in place of their address.
struct CloudDownloadView: View {
    let root: any ItemRootControllable

    @Environment(\.navigator) private var navigator
    @State private var model = CloudDownloadModel()
    @State private var confirmsReplace = false

    private var controller: CloudDownloadController {
        CloudDownloadController(itemController: root.itemControllable, editController: root.editControllable)
    }

    var body: some View {
        ManagedNavigationStack {
            Group {
                switch model.phase {
                case .scanning:
                    ProgressView {
                        Text("Checking files…", bundle: .module)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                case .downloading(let completed, let total):
                    ProgressView(value: Double(completed), total: Double(max(total, 1))) {
                        Text("Downloading \(completed) of \(total)…", bundle: .module)
                    }
                    .padding()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                case .found(let plan):
                    CloudDownloadPlanList(plan: plan, model: model)
                case .nothingFound:
                    ContentUnavailableView {
                        Label {
                            Text("All files are on this device", bundle: .module)
                        } icon: {
                            Image(systemName: "checkmark.icloud")
                        }
                    } description: {
                        Text("The files of the items are downloaded.", bundle: .module)
                    }
                case .unavailable:
                    ContentUnavailableView {
                        Label {
                            Text("No iCloud files", bundle: .module)
                        } icon: {
                            Image(systemName: "icloud.slash")
                        }
                    } description: {
                        Text("This module does not keep files in iCloud.", bundle: .module)
                    }
                case .finished(let summary):
                    CloudDownloadSummaryList(summary: summary)
                case .busy:
                    ContentUnavailableView {
                        Label {
                            Text("Another change is running", bundle: .module)
                        } icon: {
                            Image(systemName: "hourglass")
                        }
                    } description: {
                        Text("Try again when the import or repair has finished.", bundle: .module)
                    }
                }
            }
            .navigationTitle(Text("Download Files", bundle: .module))
            .frame(minHeight: 300)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button {
                        navigator.dismiss()
                    } label: {
                        Text(isFinished ? "Done" : "Cancel", bundle: .module)
                    }
                    // The download keeps running when the sheet is dismissed, so Cancel is not
                    // offered while it runs.
                    .disabled(isDownloading)
                }
                ToolbarItem(placement: .confirmationAction) {
                    if case .found = model.phase {
                        Button {
                            if model.replacesUrls {
                                confirmsReplace = true
                            } else {
                                startDownload()
                            }
                        } label: {
                            Text("Apply", bundle: .module)
                        }
                        .disabled(!model.hasSelection)
                    }
                }
            }
        }
        // Closed by a swipe or Escape the download went on and its result, with what failed, was never shown.
        .interactiveDismissDisabled(isDownloading)
        .task {
            await model.scan(with: controller)
        }
        .alert(Text("Replace URLs with iCloud files?", bundle: .module), isPresented: $confirmsReplace) {
            Button(role: .destructive) {
                startDownload()
            } label: {
                Text("Replace", bundle: .module)
            }
            Button(role: .cancel) {} label: {
                Text("Cancel", bundle: .module)
            }
        } message: {
            Text("The items use the iCloud files instead of their URLs. This cannot be undone.", bundle: .module)
        }
    }

    private func startDownload() {
        Task {
            await model.download(with: controller)
            root.folderListControllable.scheduleSearch()
        }
    }

    private var isDownloading: Bool {
        if case .downloading = model.phase { true } else { false }
    }

    private var isFinished: Bool {
        switch model.phase {
        case .finished, .nothingFound, .unavailable, .busy: true
        case .scanning, .found, .downloading: false
        }
    }
}

/// The files, one section per kind, and the option to replace the addresses. Each row has a
/// checkbox; all are on by default.
private struct CloudDownloadPlanList: View {
    let plan: CloudDownloadPlan
    let model: CloudDownloadModel

    var body: some View {
        List {
            if !plan.cloudFiles.isEmpty {
                Section {
                    ForEach(plan.cloudFiles) { entry in
                        CloudDownloadRow(model: model, entry: entry, systemImage: "icloud.and.arrow.down")
                    }
                } header: {
                    CloudDownloadSectionHeader(model: model, title: Text("In iCloud, not downloaded", bundle: .module), ids: plan.cloudFiles.map(\.id))
                } footer: {
                    Text("iCloud downloads the files in the background after you tap Apply.", bundle: .module)
                }
            }
            if !plan.urlFiles.isEmpty {
                Section {
                    ForEach(plan.urlFiles) { entry in
                        CloudDownloadUrlRow(model: model, entry: entry)
                    }
                } header: {
                    CloudDownloadUrlHeader(model: model)
                } footer: {
                    Text("Replace saves the file in the iCloud folder, downloading it first if it is not in the cache, and the item uses it instead of the URL. This cannot be undone. Remove Cache deletes the downloaded copy on this device; the item keeps its URL.", bundle: .module)
                }
            }
        }
    }
}

/// What the download did.
private struct CloudDownloadSummaryList: View {
    let summary: CloudDownloadSummary

    var body: some View {
        List {
            Section {
                if summary.requested > 0 {
                    LabeledContent {
                        Text(summary.requested, format: .number)
                    } label: {
                        Text("Requested from iCloud", bundle: .module)
                    }
                }
                if summary.downloaded > 0 {
                    LabeledContent {
                        Text(summary.downloaded, format: .number)
                    } label: {
                        Text("Downloaded to the cache", bundle: .module)
                    }
                }
                if summary.cacheRemoved > 0 {
                    LabeledContent {
                        Text(summary.cacheRemoved, format: .number)
                    } label: {
                        Text("Removed from the cache", bundle: .module)
                    }
                }
                if summary.replaced > 0 {
                    LabeledContent {
                        Text(summary.replaced, format: .number)
                    } label: {
                        Text("Saved in iCloud instead of the URL", bundle: .module)
                    }
                }
                if summary.skipped > 0 {
                    LabeledContent {
                        Text(summary.skipped, format: .number)
                    } label: {
                        Text("Skipped", bundle: .module)
                    }
                }
                if summary.requested + summary.downloaded + summary.replaced + summary.cacheRemoved == 0 {
                    Text("No file was changed.", bundle: .module)
                        .foregroundStyle(.secondary)
                }
            } footer: {
                if summary.requested > 0 {
                    Text("iCloud finishes the requested downloads in the background.", bundle: .module)
                }
            }
            if !summary.failed.isEmpty {
                Section {
                    // By place: two items may have the same name, or none.
                    ForEach(summary.failed.indices, id: \.self) { index in
                        Label {
                            Text(summary.failed[index].nonEmptyItemName)
                        } icon: {
                            Image(systemName: "exclamationmark.triangle")
                                .foregroundStyle(.orange)
                        }
                    }
                } header: {
                    Text("Failed", bundle: .module)
                }
            }
        }
    }
}

private extension String {
    /// The name of an item as a row shows it.
    var nonEmptyItemName: String {
        isEmpty ? String(localized: "Untitled", bundle: .module) : self
    }
}

/// A section title with a button that selects or deselects the whole section.
private struct CloudDownloadSectionHeader: View {
    let model: CloudDownloadModel
    let title: Text
    let ids: [UUID]

    var body: some View {
        HStack {
            title
            Spacer()
            Button {
                model.setSelected(!model.areAllSelected(ids), for: ids)
            } label: {
                if model.areAllSelected(ids) {
                    Text("Deselect All", bundle: .module)
                } else {
                    Text("Select All", bundle: .module)
                }
            }
            .buttonStyle(.borderless)
        }
    }
}

/// The title of the URL section with the menu that gives every URL file the same action. The
/// header of a list section stays at the top while the section scrolls.
private struct CloudDownloadUrlHeader: View {
    let model: CloudDownloadModel

    var body: some View {
        HStack {
            Text("Linked from a URL", bundle: .module)
            Spacer()
            Menu {
                Button {
                    model.setAllUrlActions(.download)
                } label: {
                    Text("Download All", bundle: .module)
                }
                Button {
                    model.setAllUrlActions(.replace)
                } label: {
                    Text("Replace All", bundle: .module)
                }
                Button(role: .destructive) {
                    model.setAllUrlActions(.removeCache)
                } label: {
                    Text("Remove All Caches", bundle: .module)
                }
            } label: {
                Text("Set All", bundle: .module)
            }
            .buttonStyle(.borderless)
            .fixedSize()
        }
    }
}

/// One linked remote file with the action chosen for it.
private struct CloudDownloadUrlRow: View {
    let model: CloudDownloadModel
    let entry: CloudDownloadPlan.Entry

    var body: some View {
        HStack {
            VStack(alignment: .leading) {
                Label(entry.name.nonEmptyItemName, systemImage: "link")
                Group {
                    if entry.isOnDevice {
                        Text("In the cache", bundle: .module)
                    } else {
                        Text("Not in the cache", bundle: .module)
                    }
                }
                .font(.caption)
                .foregroundStyle(.secondary)
                Text(entry.detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            Spacer()
            Picker(selection: Binding(get: { model.action(for: entry.id) }, set: { model.setAction($0, for: entry.id) })) {
                // An action that does nothing for this file is not offered. When it is chosen anyway
                // (Download All on a cached file), the row shows as skipped under that value.
                if entry.isOnDevice {
                    Text("Skipped", bundle: .module).tag(CloudDownloadAction.download)
                } else {
                    Text("Download", bundle: .module).tag(CloudDownloadAction.download)
                }
                Text("Replace", bundle: .module).tag(CloudDownloadAction.replace)
                if entry.isOnDevice {
                    Text("Remove Cache", bundle: .module).tag(CloudDownloadAction.removeCache)
                } else {
                    Text("Skipped", bundle: .module).tag(CloudDownloadAction.removeCache)
                }
            } label: {
                Text("Action", bundle: .module)
            }
            .labelsHidden()
            .pickerStyle(.menu)
            .fixedSize()
        }
    }
}

/// One iCloud file with its checkbox.
private struct CloudDownloadRow: View {
    let model: CloudDownloadModel
    let entry: CloudDownloadPlan.Entry
    let systemImage: String

    var body: some View {
        Button {
            model.toggle(entry.id)
        } label: {
            HStack {
                Image(systemName: model.isSelected(entry.id) ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(model.isSelected(entry.id) ? Color.accentColor : Color.secondary)
                VStack(alignment: .leading) {
                    Label(entry.name.nonEmptyItemName, systemImage: systemImage)
                    Text(entry.detail)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
            }
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(.isToggle)
        .accessibilityValue(model.isSelected(entry.id) ? Text("Selected", bundle: .module) : Text("Not selected", bundle: .module))
    }
}
