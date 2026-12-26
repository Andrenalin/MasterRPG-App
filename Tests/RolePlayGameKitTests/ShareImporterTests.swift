// @copyright André Trettin

#if canImport(Testing)
import CoreGraphics
import CoreRPG
import Foundation
import ImageIO
import Network
import Synchronization
import Testing
import UniformTypeIdentifiers

@testable import RolePlayGameKit

/// CODE_AUDIT_Test_2 §6.4: what the share extension accepts from other apps. The input is
/// untrusted and the extension is killed at about 120 MB, so the size caps, the type gate and
/// the rule for what is fetched from the web are tested with providers made in memory.
@MainActor
@Suite("Share extension importer", .serialized)
struct ShareImporterTests {
    private static let png = Data(base64Encoded: "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==")!

    private func dataProvider(_ data: Data, type: UTType) -> NSItemProvider {
        NSItemProvider(item: data as NSData, typeIdentifier: type.identifier)
    }

    /// A link as a host app hands it over: the item is the URL itself.
    private func linkProvider(_ url: URL) -> NSItemProvider {
        NSItemProvider(item: url as NSURL, typeIdentifier: UTType.url.identifier)
    }

    /// A file of `size` bytes that takes no space: everything after the start is a hole.
    private func sparseFile(size: Int, extension pathExtension: String) throws -> URL {
        let url = URL.temporaryDirectory.appending(path: "Share-\(UUID().uuidString).\(pathExtension)")
        try Self.png.write(to: url)
        let handle = try FileHandle(forWritingTo: url)
        defer { try? handle.close() }
        try handle.truncate(atOffset: UInt64(size))
        return url
    }

    @Test("A shared image is taken as it is")
    func imageIsTaken() async throws {
        let result = try await ItemProviderImporter().loadImages(from: [dataProvider(Self.png, type: .png)])

        #expect(result.values.map(\.imageData) == [Self.png])
        #expect(result.values.first?.preview != nil)
        #expect(result.skippedCount == 0)
    }

    @Test("Bytes that only claim to be an image are counted as skipped")
    func falseImageIsRefused() async throws {
        let result = try await ItemProviderImporter().loadImages(from: [dataProvider(Data("<html>".utf8), type: .png)])

        #expect(result.values.isEmpty)
        #expect(result.skippedCount == 1)
    }

    @Test("A type that is neither an image nor a link is not read at all")
    func otherTypeIsIgnored() async throws {
        let result = try await ItemProviderImporter().loadImages(from: [dataProvider(Self.png, type: .pdf)])

        #expect(result.values.isEmpty)
        #expect(result.skippedCount == 0)
    }

    @Test("An image file above the source cap is refused")
    func oversizedFileIsRefused() async throws {
        let file = try sparseFile(size: ByteLimits.maximumSourceFileBytes + 1, extension: "png")
        defer { try? FileManager.default.removeItem(at: file) }
        let provider = try #require(NSItemProvider(contentsOf: file))

        let result = try await ItemProviderImporter().loadImages(from: [provider])

        #expect(result.values.isEmpty)
        #expect(result.skippedCount == 1)
    }

    @Test("A large image is downsampled to at most 4096 pixels")
    func largeImageIsDownsampled() async throws {
        // Uncompressed, so 5000 x 1000 pixels are well above the 8 MiB that pass through.
        let context = try #require(CGContext(
            data: nil, width: 5_000, height: 1_000, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        let image = try #require(context.makeImage())
        let output = NSMutableData()
        let destination = try #require(CGImageDestinationCreateWithData(output, UTType.tiff.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(destination, image, [kCGImagePropertyTIFFDictionary: [kCGImagePropertyTIFFCompression: 1]] as CFDictionary)
        try #require(CGImageDestinationFinalize(destination))
        let large = output as Data
        try #require(large.count > SharedImageDownsampling.maximumRawImageByteSize)

        let result = try await ItemProviderImporter().loadImages(from: [dataProvider(large, type: .tiff)])

        let stored = try #require(result.values.first?.imageData)
        let source = try #require(CGImageSourceCreateWithData(stored as CFData, nil))
        let properties = try #require(CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any])
        #expect(properties[kCGImagePropertyPixelWidth] as? Int == 4_096)
        #expect(stored.count < large.count)
    }

    @Test("Images past the payload budget are dropped and counted")
    func payloadBudget() async throws {
        // Each one passes through unchanged; the eighth reaches the 60 MiB budget.
        let nearlyEightMebibytes = Self.png + Data(count: SharedImageDownsampling.maximumRawImageByteSize - 100_000)
        let providers = (0..<10).map { _ in dataProvider(nearlyEightMebibytes, type: .png) }

        let result = try await ItemProviderImporter().loadImages(from: providers)

        #expect(result.values.count == 8)
        #expect(result.skippedCount == 2)
    }

    @Test("Shared text is read, from a string and from a text file")
    func textIsRead() async throws {
        let file = URL.temporaryDirectory.appending(path: "Share-\(UUID().uuidString).txt")
        try Data("from a file".utf8).write(to: file)
        defer { try? FileManager.default.removeItem(at: file) }

        let result = try await ItemProviderImporter().loadTexts(from: [
            NSItemProvider(item: "shared" as NSString, typeIdentifier: UTType.plainText.identifier),
            NSItemProvider(item: file as NSURL, typeIdentifier: UTType.plainText.identifier)
        ])

        #expect(result.values == ["shared", "from a file"])
        #expect(result.skippedCount == 0)
    }

    @Test("A text file above 5 MiB is refused")
    func oversizedTextIsRefused() async throws {
        let file = try sparseFile(size: 5 * ByteUnit.mebibyte + 1, extension: "txt")
        defer { try? FileManager.default.removeItem(at: file) }

        let result = try await ItemProviderImporter().loadTexts(from: [
            NSItemProvider(item: file as NSURL, typeIdentifier: UTType.plainText.identifier)
        ])

        #expect(result.values.isEmpty)
        #expect(result.skippedCount == 1)
    }

    @Test("A shared link that names no image file is never requested")
    func webPageIsNotFetched() async throws {
        let server = try LoopbackImageServer(body: Self.png)
        defer { server.stop() }
        let port = try #require(await server.start())
        let page = try #require(URL(string: "http://127.0.0.1:\(port)/page.html"))

        let result = try await ItemProviderImporter().loadImages(from: [linkProvider(page)])

        #expect(result.values.isEmpty)
        #expect(result.skippedCount == 1)
        #expect(server.requestCount == 0)
    }

    @Test("A shared link to an image is downloaded, and only an image answer is taken",
          arguments: ["image/png", "text/html"])
    func imageLinkIsFetched(contentType: String) async throws {
        let server = try LoopbackImageServer(body: Self.png, contentType: contentType)
        defer { server.stop() }
        let port = try #require(await server.start())
        let link = try #require(URL(string: "http://127.0.0.1:\(port)/picture.png"))

        let result = try await ItemProviderImporter().loadImages(from: [linkProvider(link)])

        #expect(server.requestCount == 1)
        #expect(result.values.map(\.imageData) == (contentType == "image/png" ? [Self.png] : []))
        #expect(result.skippedCount == (contentType == "image/png" ? 0 : 1))
    }
}

/// Answers every connection on the loopback interface with the same body, and counts them.
private final class LoopbackImageServer: Sendable {
    private let listener: NWListener
    private let response: Data
    private let requests = Mutex(0)

    var requestCount: Int { requests.withLock { $0 } }

    init(body: Data, contentType: String = "image/png") throws {
        let parameters = NWParameters.tcp
        parameters.requiredInterfaceType = .loopback
        listener = try NWListener(using: parameters, on: .any)
        response = Data("HTTP/1.1 200 OK\r\nContent-Type: \(contentType)\r\nContent-Length: \(body.count)\r\nConnection: close\r\n\r\n".utf8) + body
    }

    /// The port the server listens on, or `nil` when it could not start.
    func start() async -> UInt16? {
        listener.newConnectionHandler = { [response, weak self] connection in
            self?.requests.withLock { $0 += 1 }
            connection.start(queue: .global())
            connection.receive(minimumIncompleteLength: 1, maximumLength: 65_536) { _, _, _, _ in
                connection.send(content: response, isComplete: true, completion: .contentProcessed { _ in connection.cancel() })
            }
        }
        listener.start(queue: .global())
        let listening = await awaitCondition { [listener] in
            if case .ready = listener.state { true } else { false }
        }
        return listening ? listener.port?.rawValue : nil
    }

    func stop() {
        listener.cancel()
    }
}
#endif
