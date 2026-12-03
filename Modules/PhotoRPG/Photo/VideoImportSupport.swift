// @copyright André Trettin

import SwiftUI

#if !os(tvOS)
import CoreTransferable
import UniformTypeIdentifiers

/// A video picked from the Photos library, copied to a temporary file: loaded as a file and never
/// as `Data`, because a video can be hundreds of megabytes. The file sits in its own temporary
/// folder, which the importer removes.
struct PhotoPickedMovie: Transferable {
    let url: URL

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(contentType: .movie) { movie in
            SentTransferredFile(movie.url)
        } importing: { received in
            let folder = URL.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let destination = folder.appending(path: received.file.lastPathComponent, directoryHint: .notDirectory)
            try FileManager.default.copyItem(at: received.file, to: destination)
            return PhotoPickedMovie(url: destination)
        }
    }
}
#endif

/// What shows while a video is loaded and converted to a size every game can share.
struct VideoImportProgressView: View {
    let progress: Double
    let onCancel: () -> Void

    var body: some View {
        VStack {
            ProgressView(value: progress) {
                Text("Preparing Video", bundle: .module)
            }
            Button(role: .cancel, action: onCancel) {
                Text("Cancel", bundle: .module)
            }
        }
        .padding()
        .frame(maxWidth: 320)
        .background(.regularMaterial, in: .rect(cornerRadius: 24))
    }
}

#Preview("Video import progress") {
    VideoImportProgressView(progress: 0.4) {}
}
