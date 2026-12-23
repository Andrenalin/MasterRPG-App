// @copyright André Trettin

#if !os(tvOS)

import SwiftUI

/// The sheet of a running "from PDF" import: what is being done, how far it is, and Cancel.
public struct PdfImportProgressSheet: View {
    /// - Parameter fraction: 0...1 of the run; `nil` when there is nothing to measure.
    /// - Parameter isFinishing: Cancel was asked for while the items are saved: the button waits for the save.
    public init(title: Text, fraction: Double? = nil, detail: String? = nil, isFinishing: Bool = false, onCancel: @escaping () -> Void) {
        self.title = title
        self.fraction = fraction
        self.detail = detail
        self.isFinishing = isFinishing
        self.onCancel = onCancel
    }

    private let title: Text
    private let fraction: Double?
    private let detail: String?
    private let isFinishing: Bool
    private let onCancel: () -> Void

    public var body: some View {
        VStack {
            Spacer()
            if let fraction {
                ProgressView(value: fraction) {
                    title
                } currentValueLabel: {
                    if let detail {
                        Text(detail)
                    }
                }
            } else {
                ProgressView {
                    title
                }
            }
            Spacer()
            Button(role: .cancel) {
                onCancel()
            } label: {
                Text("Cancel", bundle: .module)
            }
            .buttonStyle(.bordered)
            .keyboardShortcut(.cancelAction)
            .disabled(isFinishing)
        }
        .scenePadding()
        .interactiveDismissDisabled()
        .accessibilityElement(children: .contain)
    }
}

#endif
