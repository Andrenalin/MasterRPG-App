// @copyright André Trettin

import SwiftUI

/// Review text can contain RPG links; render them read-only without toggling.
struct SingleReviewLinkText: View {
    init(text: String) {
        self.text = text
        // Boxed: `State(initialValue:)` keeps only the first value, and building the model in
        // every init parsed the text on every parent render. See CODE_AUDIT_30 §8.3.
        _model = State(initialValue: LazyBox { LinkHighlightTextModel(linkControllable: nil, text: text) })
    }

    let text: String
    @State private var model: LazyBox<LinkHighlightTextModel>

    var body: some View {
        LinkHighlightTextView(model: model.value)
            .onChange(of: text) { _, newText in
                model.value.reset(text: newText)
            }
    }
}

#Preview { SingleReviewLinkText(text: "Visit [the shrine](RPG://ADVENTURE/preview).") }
