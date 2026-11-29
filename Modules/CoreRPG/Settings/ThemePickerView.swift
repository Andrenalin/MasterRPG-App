// @copyright André Trettin

import SwiftUI

public struct ThemePickerView: View {
    public init() {}

    @Environment(AppSettingsModel.self) private var settingsModel
    @Environment(\.dismiss) private var dismiss

    public var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(alignment: .leading) {
                    if !settingsModel.recentThemeIds.isEmpty {
                        ThemeGridSection(
                            title: LocalizedStringResource("Recent", bundle: .module),
                            themeIds: settingsModel.recentThemeIds
                        )
                    }

                    ThemeGridSection(
                        title: LocalizedStringResource("Presets", bundle: .module),
                        themeIds: AppThemeId.allCases
                    )
                }
                .padding()
            }
            .themedSurface()
            .navigationTitle(Text("Choose Theme", bundle: .module))
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(
                        String(localized: "Done", bundle: .module),
                        action: dismiss.callAsFunction
                    )
                }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }
}

#Preview {
    ThemePickerView()
        .environment(AppSettingsModel.previewFixture(appThemeId: .midnight))
}
