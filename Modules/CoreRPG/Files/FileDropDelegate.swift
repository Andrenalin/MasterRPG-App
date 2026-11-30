// @copyright André Trettin

#if !os(tvOS)
import SwiftUI
import UniformTypeIdentifiers
import os.log

public struct FileDropDelegate: DropDelegate {
    public init(for types: [UTType], updateFile: @escaping (URL) -> Void) {
        self.types = types
        self.updateFile = updateFile
    }

    let types: [UTType]
    let updateFile: (URL) -> Void

    public func validateDrop(info: DropInfo) -> Bool {
        info.hasItemsConforming(to: types)
    }

    public func dropEntered(info _: DropInfo) {
#if os(macOS)
        NSSound(named: "Morse")?.play()
#endif
    }

    public func performDrop(info: DropInfo) -> Bool {
        receiveDrop(itemProviders: info.itemProviders(for: [.fileURL]))
    }

    /// Whether a dropped file is of one of the accepted types. `validateDrop` only checks that
    /// one item conforms; a multi-file drop handed every file on. See CODE_AUDIT_31 §5.46.
    nonisolated static func accepts(_ url: URL, types: [UTType]) -> Bool {
        let fileType = (try? url.resourceValues(forKeys: [.contentTypeKey]).contentType)
            ?? UTType(filenameExtension: url.pathExtension)
        guard let fileType else { return false }
        return types.contains { fileType.conforms(to: $0) }
    }

    /// - Returns: Whether any item can be loaded as a file. It returned `true` for a drop with
    ///   none. See CODE_AUDIT_31 §5.46.
    func receiveDrop(itemProviders: [NSItemProvider]) -> Bool {
        var isAccepted = false
        let types = types
        for provider in itemProviders {
            guard provider.canLoadObject(ofClass: URL.self) else { continue }
            isAccepted = true
            let _ = provider.loadObject(ofClass: URL.self) { object, error in
                if let url = object {
                    guard Self.accepts(url, types: types) else {
                        Logger.fileStore.info("FileDropDelegate: skipped a dropped file of another type")
                        return
                    }
                    Task { @MainActor in
                        updateFile(url)
                    }
                } else if let error {
                    // Previously dropped silently — the drop looked like a no-op with no
                    // indication a file was rejected. See CODE_AUDIT_9 §4.1.
                    Logger.fileStore.error("FileDropDelegate: failed to load dropped URL: \(error.logIdentifier, privacy: .public) \(error.localizedDescription, privacy: .private)")
                }
            }
        }
        return isAccepted
    }

    public func dropUpdated(info _: DropInfo) -> DropProposal? {
        nil
    }

    public func dropExited(info _: DropInfo) {}
}

#endif
