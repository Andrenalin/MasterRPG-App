// @copyright André Trettin

#if !os(tvOS)

import CoreRPG
import GeneratorRPG
import SwiftUI

/// The sheet a "from PDF" import chooses its PDF with: the list of PDFs, the switch for reusing what the library has, Cancel
/// and, where going on without a choice is possible, a second button.
public struct PdfImportPickerSheet<List: View>: View {
    /// - Parameter name: the name of the sheet's navigation stack.
    /// - Parameter skipTitle: a button that goes on without choosing; `nil` shows none.
    public init(
        name: String, title: Text, skipTitle: Text? = nil, onSkip: @escaping () -> Void = {}, onCancel: @escaping () -> Void,
        @ViewBuilder list: @escaping () -> List
    ) {
        self.name = name
        self.title = title
        self.skipTitle = skipTitle
        self.onSkip = onSkip
        self.onCancel = onCancel
        self.list = list
    }

    private let name: String
    private let title: Text
    private let skipTitle: Text?
    private let onSkip: () -> Void
    private let onCancel: () -> Void
    private let list: () -> List

    public var body: some View {
        ManagedNavigationStack(name: name) {
            list()
                .safeAreaInset(edge: .bottom) {
                    PdfImportReuseToggle()
                        .padding()
                        .background(.bar)
                }
                .navigationTitle(title)
                .navigationBarTitleDisplayModeAll(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button(role: .cancel) {
                            onCancel()
                        } label: {
                            Image(systemName: "xmark.circle")
                        }
                        .accessibilityLabel(Text("Cancel", bundle: .module))
                    }
                    if let skipTitle {
                        ToolbarItem(placement: .confirmationAction) {
                            Button {
                                onSkip()
                            } label: {
                                skipTitle
                            }
                        }
                    }
                }
        }
    }
}

/// What an import screen shows when the PDF could not be read. The texts come from the module of the import.
public struct PdfImportFailedView: View {
    public init(title: Text, message: String, dismissTitle: Text, onDismiss: @escaping () -> Void) {
        self.title = title
        self.message = message
        self.dismissTitle = dismissTitle
        self.onDismiss = onDismiss
    }

    private let title: Text
    private let message: String
    private let dismissTitle: Text
    private let onDismiss: () -> Void

    public var body: some View {
        ContentUnavailableView {
            Label {
                title
            } icon: {
                Image(systemName: "exclamationmark.triangle")
            }
        } description: {
            Text(message)
        } actions: {
            Button {
                onDismiss()
            } label: {
                dismissTitle
            }
            .buttonStyle(.borderedProminent)
        }
    }
}

/// What an import screen shows when there is no review to open.
public struct PdfImportNothingToReviewView: View {
    public init(title: Text) {
        self.title = title
    }

    private let title: Text

    public var body: some View {
        ContentUnavailableView {
            Label {
                title
            } icon: {
                Image(systemName: "checklist")
            }
        }
    }
}

/// The screen of a running import: the page that is read with a scanner over it, and beside it (compact width: below it) what
/// has been found and made.
public struct PdfImportExtractionLayout<Info: View>: View {
    public init(
        snapshot: PdfPageSnapshot?, page: Int?, areas: [PdfPageArea], isScanning: Bool, @ViewBuilder info: @escaping () -> Info
    ) {
        self.snapshot = snapshot
        self.page = page
        self.areas = areas
        self.isScanning = isScanning
        self.info = info
    }

    private let snapshot: PdfPageSnapshot?
    private let page: Int?
    private let areas: [PdfPageArea]
    private let isScanning: Bool
    private let info: () -> Info

#if os(iOS)
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
#endif

    public var body: some View {
        GeometryReader { proxy in
            layout {
                PdfScanPageView(snapshot: snapshot, page: page, areas: areas, isScanning: isScanning)
                    // Above the data the page takes a third of the height, so the list of what is saved has room.
                    .frame(maxHeight: isCompact ? proxy.size.height / 3 : .infinity)
                info()
            }
        }
        .scenePadding()
    }

    /// Compact width: the page above, the data below. Otherwise: page left, data right.
    private var layout: AnyLayout {
        isCompact ? AnyLayout(VStackLayout()) : AnyLayout(HStackLayout())
    }

    private var isCompact: Bool {
#if os(iOS)
        horizontalSizeClass == .compact
#else
        false
#endif
    }
}

#endif
