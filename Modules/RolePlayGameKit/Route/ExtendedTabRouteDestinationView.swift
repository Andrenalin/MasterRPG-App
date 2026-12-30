// @copyright André Trettin

import AudioRPG
import CoreRPG
import DiceRPG
import MapRPG
import PdfRPG
import PhotoRPG
import RuleRPG
import SpaceRPG
import SwiftUI
import TableRPG
import WeatherRPG

#if !os(tvOS)
import GeneratorRPG
#endif

struct ExtendedTabRouteDestinationView: View {
    let route: ExtendedTabRoute
    @Environment(AppModel.self) private var appModel

    var body: some View {
        Group {
            ExtendedTabModuleView(route: route)
        }
        .onAppear {
            // The route can arrive by deep link or restore instead of a tap on the editors grid,
            // so the model learns which module is on screen here. The layout switch reads it.
            if appModel.selectedExtendedModule != route {
                appModel.selectedExtendedModule = route
            }
        }
    }

}

private struct ExtendedTabModuleView: View {
    let route: ExtendedTabRoute
    @Environment(AppModel.self) private var appModel

    var body: some View {
        switch route {
        case .audios:
            AudioFactory.rootView()
        case .dice:
            DiceFactory.rootView()
        case .generator:
#if os(tvOS)
            EmptyView()
#else
            GeneratorRootFactory.rootView()
#endif
        case .maps:
            MapRootFactory.rootView()
        case .pdfs:
            PdfFactory.rootView()
        case .photos:
            PhotoFactory.rootView()
        case .rules:
            RuleFactory.rootView()
        case .space:
            SpaceFactory.rootView()
        case .tables:
            TableFactory.rootView()
        case .weathers:
            WeatherFactory.rootView()
        case .settings:
            SettingsView(store: appModel)
        }
    }
}

#Preview("Settings editor destination") {
    ExtendedTabRouteDestinationView(route: .settings)
        .environment(AppModel())
}
