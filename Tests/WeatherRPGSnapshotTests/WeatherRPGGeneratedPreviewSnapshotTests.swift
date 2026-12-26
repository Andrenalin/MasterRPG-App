// @copyright André Trettin

import Foundation
import SnapshotTesting
import SwiftData
import SwiftUI
import Testing
import Combine
import CoreRPG
import PhotoRPG
@testable import WeatherRPG

@MainActor
@Suite(.serialized, .snapshots, .tags(.snapshot))
struct WeatherRPGGeneratedPreviewSnapshotTests {
    // snapshot-root: WeatherRPG::LinkRootView
    @Test("LinkRootView")
    func snapshotLinkRootView() async throws {
        try await assertPreviewSnapshot("LinkRootView") {
            WeatherRPG.LinkRootView(type: .window, itemSelectionModel: ItemSelectionModel())
        }
    }

    // snapshot-root: WeatherRPG::WeatherRootView
    @Test("WeatherRootView")
    func snapshotWeatherRootView() async throws {
        try await assertPreviewSnapshot("WeatherRootView") {
            ManagedNavigationStack {
                WeatherRPG.WeatherRootView(restoresState: false)
            }
        }
    }

    // snapshot-root: WeatherRPG::ViewerRouteDestinationView
    @Test("ViewerRouteDestinationView")
    func snapshotViewerRouteDestinationView() async throws {
        try await assertPreviewSnapshot("ViewerRouteDestinationView") {
            WeatherRPG.ViewerRouteDestinationView(itemId: WeatherModel.previewId)
        }
    }

    // snapshot-root: WeatherRPG::WeatherRouteDestinationView
    @Test("WeatherRouteDestinationView")
    func snapshotWeatherRouteDestinationView() async throws {
        try await assertPreviewSnapshot("WeatherRouteDestinationView") {
            WeatherRPG.WeatherRouteDestinationView(itemId: WeatherModel.previewId)
        }
    }

    // snapshot-root: WeatherRPG::InlineRowViewer
    @Test("InlineRowViewer")
    func snapshotInlineRowViewer() async throws {
        try await assertPreviewSnapshot("InlineRowViewer") {
            WeatherRPG.InlineRowViewer(
                source: ItemRowModel(itemId: MockData.previewId, typeId: .weather),
                destination: ItemRowModel(itemId: .fixture2, entryId: nil, typeId: .table),
                useGame: false,
                isAnimating: false
            )
        }
    }

    // snapshot-root: WeatherRPG::CloudsView
    @Test("CloudsView")
    func snapshotCloudsView() async throws {
        try await assertPreviewSnapshot("CloudsView") {
            WeatherRPG.CloudsView(thickness: .regular, topTint: .sunriseCloudStart, bottomTint: .sunriseCloudEnd, deterministic: true)
                .frame(width: 400, height: 200)
                .background(.blue)
        }
    }

    // snapshot-root: WeatherRPG::StarsView
    @Test("StarsView")
    func snapshotStarsView() async throws {
        try await assertPreviewSnapshot("StarsView") {
            Group {
                WeatherRPG.StarsView(deterministic: true)
                    .frame(width: 300, height: 150)
                StarsView(deterministic: true)
                    .frame(width: 600, height: 150)
            }
            .background(.black)
        }
    }

    // snapshot-root: WeatherRPG::StormView
    @Test("StormView")
    func snapshotStormView() async throws {
        try await assertPreviewSnapshot("StormView") {
            WeatherRPG.StormView(type: .rain, direction: .zero, strength: 200)
        }
    }

    private func assertPreviewSnapshot<Content: View>(
        _ name: String,
        @ViewBuilder content: () -> Content
    ) async throws {
        let container = try await WeatherRPGGeneratedPreviewSnapshotTestsFixtureCache.modelContainer()
        assertRepositorySnapshot(
            of: content()
                .modifier(MockRootViewModifier(modelContext: container.mainContext))
                .environment(AppFocusModel())
                .environment(SearchBarVisibleModel())
                .modelContainer(container)
                .deterministicSnapshotEnvironment()
                .transaction { transaction in
                    transaction.animation = nil
                    transaction.disablesAnimations = true
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(.background),
            as: .screen(),
            named: name
        )
    }
}

@MainActor
private enum WeatherRPGGeneratedPreviewSnapshotTestsFixtureCache {
    private static var cachedContainer: ModelContainer?

    static func modelContainer() async throws -> ModelContainer {
        if let cachedContainer {
            return cachedContainer
        }
        let container = try await MockData.makeSharedContext()
        cachedContainer = container
        return container
    }
}
