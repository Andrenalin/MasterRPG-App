// @copyright André Trettin

import SwiftUI

/// The source line of a Rule, shown for an imported Rule only.
struct RuleSourceRow: View {
    let model: RuleModel

    var body: some View {
        if !model.sourceMetadata.isEmpty {
            RuleSourceView()
        }
    }
}

/// One line saying that a Rule came from a virtual tabletop.
struct RuleSourceView: View {
    var body: some View {
        Label {
            Text("Rule Source: VTT", bundle: .ruleModule)
        } icon: {
            Image(systemName: "shippingbox")
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
    }
}

#Preview {
    RuleSourceView()
}
