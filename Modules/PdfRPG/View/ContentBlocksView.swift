// @copyright André Trettin

#if !os(tvOS)

import CoreRPG
import GeneratorRPG
import SwiftUI

/// View displaying extracted PDF content with selectable properties
public struct ContentBlocksView: View {

    let content: [BlockEntryGenModel]
    /// The pages of the PDF, to say when not all of them were read.
    private let pageCount: Int

    public init(content: [BlockEntryGenModel], pageCount: Int = 0) {
        self.content = content
        self.pageCount = pageCount
    }

    public var body: some View {
        Form {
            Section {
                ForEach(content) { block in
                    Text(verbatim: block.title)
                    Text(verbatim: block.content)
                }
            } footer: {
                if pageCount > PdfContentExtractionLimits.maximumPages {
                    Text("Only the first \(PdfContentExtractionLimits.maximumPages) of \(pageCount) pages were read.", bundle: .module)
                }
            }
        }
#if os(macOS)
        .formStyle(.grouped)
#endif


    }
}

#Preview {
    ContentBlocksView(content: [
        BlockEntryGenModel(
            title: "The Forgotten Shrine",
            content: "A weathered stone doorway leads into a quiet underground chamber."
        )
    ])
}

#endif
