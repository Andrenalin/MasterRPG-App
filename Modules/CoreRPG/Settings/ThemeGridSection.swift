// @copyright André Trettin

import SwiftUI

struct ThemeGridSection: View {
    let title: LocalizedStringResource
    let themeIds: [AppThemeId]

    @Environment(AppSettingsModel.self) private var settingsModel

    private let columns = [
        GridItem(.adaptive(minimum: 138), spacing: 16)
    ]

    var body: some View {
        VStack(alignment: .leading) {
            Text(title)
                .font(.headline)
                .foregroundStyle(.secondary)

            LazyVGrid(columns: columns, spacing: 16) {
                ForEach(themeIds) { themeId in
                    Button {
                        settingsModel.appThemeId = themeId
                    } label: {
                        ThemePreviewCard(
                            themeId: themeId,
                            showsName: true,
                            isSelected: settingsModel.appThemeId == themeId
                        )
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(Text(themeId.localizedName))
                    .accessibilityValue(
                        settingsModel.appThemeId == themeId
                            ? Text("Selected", bundle: .module)
                            : Text(verbatim: "")
                    )
                    .accessibilityAddTraits(
                        settingsModel.appThemeId == themeId ? .isSelected : []
                    )
                }
            }
        }
    }
}

#Preview("Theme grid") {
    ScrollView {
        ThemeGridSection(
            title: "Themes",
            themeIds: AppThemeId.allCases
        )
        .padding()
    }
    .environment(AppSettingsModel.previewFixture(appThemeId: .midnight))
}
