// @copyright André Trettin

import CoreGraphics
import Foundation
import Testing

@testable import MapRPG

@MainActor
@Suite("Code audit 32, concurrency")
struct CodeAudit32ConcurrencyTests {
    /// The pictures of a texture, handed out when the test says so.
    @MainActor
    private final class Pictures {
        private var waiting: [CheckedContinuation<CGImage?, Never>] = []
        var requests: Int { waiting.count }

        func load() async -> CGImage? {
            await withCheckedContinuation { waiting.append($0) }
        }

        func deliver(_ image: CGImage?, request: Int = 0) {
            waiting[request].resume(returning: image)
        }
    }

    private func image(side: Int) throws -> CGImage {
        let context = try #require(CGContext(
            data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        return try #require(context.makeImage())
    }

    private func wait(until condition: () -> Bool) async {
        while !condition() { await Task.yield() }
    }

    @Test("A texture whose first load is cancelled and asked again is not lost")
    func cancelledLoadKeepsTexture() async throws {
        let store = MapStructureTextureStore()
        let pictures = Pictures()
        let photoId = UUID()
        let key = MapStructureTextureKey(photoId: photoId, version: 1)

        // Given a load that is replaced while the picture is on its way.
        let first = Task { await store.load([photoId], key: { _ in key }, picture: { _ in await pictures.load() }) }
        await wait { pictures.requests == 1 }
        first.cancel()
        let second = Task { await store.load([photoId], key: { _ in key }, picture: { _ in await pictures.load() }) }
        for _ in 0..<20 { await Task.yield() }

        // When the picture arrives.
        pictures.deliver(try image(side: 2))
        _ = await first.value
        let changed = await second.value

        // Then it is kept, was loaded once, and the second caller learns of it.
        #expect(store.images[photoId] != nil)
        #expect(pictures.requests == 1)
        #expect(changed)
    }

    @Test("A slower load of an older state of a photo does not replace the newer picture")
    func olderLoadIsDropped() async throws {
        let store = MapStructureTextureStore()
        let pictures = Pictures()
        let photoId = UUID()
        let old = MapStructureTextureKey(photoId: photoId, version: 1)
        let new = MapStructureTextureKey(photoId: photoId, version: 2)

        let first = Task { await store.load([photoId], key: { _ in old }, picture: { _ in await pictures.load() }) }
        await wait { pictures.requests == 1 }
        let second = Task { await store.load([photoId], key: { _ in new }, picture: { _ in await pictures.load() }) }
        await wait { pictures.requests == 2 }

        pictures.deliver(try image(side: 4), request: 1)
        _ = await second.value
        pictures.deliver(try image(side: 2), request: 0)
        _ = await first.value

        #expect(store.images[photoId]?.width == 4)
    }

    @Test("A preview that is cancelled builds nothing more")
    func cancelledSettlementStops() async {
        var settings = MapSettlementSettings()
        settings.seed = 7
        #expect(!MapSettlementBuilder.build(settings, stopsWhenCancelled: true).buildings.isEmpty)

        let abandoned = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return (MapSettlementBuilder.build(settings, stopsWhenCancelled: true), MapSettlementBuilder.build(settings))
        }
        let (preview, saved) = await abandoned.value

        #expect(preview.buildings.isEmpty)
        #expect(preview.streets.isEmpty)
        // A place that is saved is built to the end.
        #expect(!saved.buildings.isEmpty)
    }
}
