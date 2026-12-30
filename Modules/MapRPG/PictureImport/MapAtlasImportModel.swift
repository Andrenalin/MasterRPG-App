// @copyright André Trettin

#if !os(tvOS)

import CoreGraphics
import CoreRPG
import Foundation
import GeneratorRPG
import ImageIO
import Observation
import PhotoRPG

/// "Add Maps from Files": reads pictures and map books (PDF), finds on an overview map where each belongs, and after the
/// game master's review makes them maps behind frames of it.
@MainActor @Observable
final class MapAtlasImportModel {
    enum Phase: Equatable {
        case idle
        case reading
        case review
        case saving
        /// The maps were made: how many, and on which map.
        case finished(count: Int, overview: String)
        case failed(Failure)
    }

    enum Failure: Equatable {
        /// The overview map has no picture that can be read.
        case noOverview
        /// No file held a picture.
        case noPictures
        /// No map could be saved.
        case notSaved
    }

    /// The map the others are placed on.
    struct Overview {
        var mapId: UUID
        var name: String
        var image: CGImage
    }

    init(root: MapRootModel) {
        self.root = root
    }

    private(set) var phase = Phase.idle
    /// The overview map whose files are being chosen.
    var choosingFor: UUID?
    private(set) var overview: Overview?
    var entries: [MapAtlasEntry] = []
    /// Small copies of the pictures for the review, by entry.
    private(set) var thumbnails: [UUID: CGImage] = [:]
    /// The pictures read or saved so far, and how many there are.
    private(set) var completed = 0
    private(set) var total = 0

    /// The longer side of the copy of a picture that is looked for on the overview.
    nonisolated private static let searchSide = 1200
    nonisolated private static let thumbnailSide = 200
    /// Pictures looked for at once: each holds its own working memory.
    private static let parallelSearches = 3

    @ObservationIgnored private weak var root: MapRootModel?
    /// The picture files, kept on disk through the review: a map book would fill the memory.
    @ObservationIgnored private var files: [UUID: URL] = [:]
    @ObservationIgnored private var folder: URL?
    /// The files and pages no picture could be read from.
    private(set) var unreadable: [String] = []
    /// The names the pictures came with, for one whose name was deleted in the review.
    @ObservationIgnored private var givenNames: [UUID: String] = [:]
    @ObservationIgnored private var existing: [MapAtlasRegion] = []
    @ObservationIgnored private var task: Task<Void, Never>?

    /// How many maps "Create" would make.
    var chosenCount: Int { entries.count { $0.isIncluded && $0.canBeIncluded } }

    var isPresented: Bool { phase != .idle }

    /// Reads the files and places their pictures on the map `mapId`.
    func start(mapId: UUID, urls: [URL]) {
        guard !urls.isEmpty, phase == .idle else { return }
        phase = .reading
        completed = 0
        total = 0
        task = Task { await read(mapId: mapId, urls: urls) }
    }

    func read(mapId: UUID, urls: [URL]) async {
        phase = .reading
        guard let root, await root.itemControllable.item(for: mapId) != nil,
              let map = root.itemController.itemSync(for: mapId, noGame: true), let photoId = map.photoId,
              let upright = await root.photoRoot.fetchPhotoAnalysisImage(for: photoId),
              // Frames are fractions of the map as it is shown, which may be turned.
              let image = await MapPicturePixels.turned(upright, degrees: root.shownDegrees(of: map, photoId: photoId)),
              let locator = MapPictureLocator(map: image) else {
            if !Task.isCancelled { phase = .failed(.noOverview) }
            return
        }
        // Every step below may end after the import was cancelled, or after another one began.
        guard !Task.isCancelled else { return }
        overview = Overview(mapId: mapId, name: map.name, image: image)

        let books = urls.filter(Self.isBook)
        let shortNames = Dictionary(
            zip(books, MapPictureAtlas.shortNames(for: books.map { $0.deletingPathExtension().lastPathComponent })),
            uniquingKeysWith: { first, _ in first }
        )
        var sources: [Source] = []
        var empty: [String] = []
        for url in urls {
            let found = await Self.sources(at: url, name: shortNames[url] ?? url.deletingPathExtension().lastPathComponent)
            guard !Task.isCancelled else { return }
            if found.isEmpty { empty.append(url.lastPathComponent) }
            sources += found
        }
        guard !sources.isEmpty else {
            phase = .failed(.noPictures)
            return
        }
        unreadable = empty
        total = sources.count
        let regions = await root.atlasRegions(of: mapId)
        guard !Task.isCancelled else { return }
        existing = regions
        let pictures = await locate(sources, with: locator)
        guard !Task.isCancelled else { return }
        // A picture of the whole overview is no map within it.
        let whole = MapAtlasRegion(mapId: mapId, name: map.name, rect: CGRect(x: 0, y: 0, width: 1, height: 1))
        entries = MapPictureAtlas.entries(for: pictures, existing: existing + [whole])
        givenNames = Dictionary(uniqueKeysWithValues: pictures.map { ($0.id, $0.name) })
        phase = .review
    }

    /// Makes the chosen maps.
    func create() {
        guard phase == .review, chosenCount > 0 else { return }
        phase = .saving
        task = Task { await save() }
    }

    func save() async {
        guard let root, let overview else { return }
        phase = .saving
        let steps = MapPictureAtlas.steps(for: entries, existing: existing)
        completed = 0
        total = steps.count
        let names = Dictionary(uniqueKeysWithValues: entries.map { entry in
            let typed = entry.picture.name.trimmingCharacters(in: .whitespacesAndNewlines)
            return (entry.id, typed.isEmpty ? givenNames[entry.id] ?? "" : typed)
        })
        let made = await root.saveAtlas(steps, overviewId: overview.mapId) { id in
            guard let file = files[id], let data = try? Data(contentsOf: file, options: .mappedIfSafe), let name = names[id] else {
                return nil
            }
            return (name, data)
        } progress: { done in
            completed = done
        }
        // Cancelled: the sheet is to close, the maps made so far stay.
        let isCancelled = Task.isCancelled
        reset()
        if !isCancelled {
            phase = made.isEmpty ? .failed(.notSaved) : .finished(count: made.count, overview: overview.name)
        }
    }

    /// Ends the import; maps that are made already stay.
    func cancel() {
        task?.cancel()
        // While saving, the task ends by itself once the frames of the made maps are written.
        if phase != .saving { reset() }
    }

    private func reset() {
        phase = .idle
        entries = []
        files = [:]
        if let folder { try? FileManager.default.removeItem(at: folder) }
        folder = nil
        unreadable = []
        givenNames = [:]
        thumbnails = [:]
        overview = nil
        existing = []
        task = nil
    }

    // MARK: - Preview

    /// A review with one picture of each kind, for the preview.
    static var preview: MapAtlasImportModel {
        let model = MapAtlasImportModel(root: MapRootModel.previewFixture())
        let context = CGContext(
            data: nil, width: 400, height: 300, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
        )
        context?.setFillColor(red: 0.2, green: 0.3, blue: 0.5, alpha: 1)
        context?.fill(CGRect(x: 0, y: 0, width: 400, height: 300))
        context?.setFillColor(red: 0.8, green: 0.75, blue: 0.55, alpha: 1)
        context?.fillEllipse(in: CGRect(x: 40, y: 30, width: 320, height: 240))
        guard let image = context?.makeImage() else { return model }
        model.overview = Overview(mapId: UUID(), name: "Caera", image: image)
        let pictures = [
            MapAtlasPicture(name: "Freie Lande", pixelWidth: 4000, match: MapPictureMatch(rect: CGRect(x: 0.5, y: 0.25, width: 0.36, height: 0.3), score: 0.94)),
            MapAtlasPicture(name: "Vandria", pixelWidth: 1956, match: MapPictureMatch(rect: CGRect(x: 0.2, y: 0.45, width: 0.2, height: 0.2), score: 0.93)),
            MapAtlasPicture(name: "Kartenwerk, page 3", pixelWidth: 1214, match: nil)
        ]
        model.entries = MapPictureAtlas.entries(for: pictures, existing: [])
        for picture in pictures { model.thumbnails[picture.id] = image }
        model.phase = .review
        return model
    }

    // MARK: - Reading

    /// A picture to be looked for.
    private struct Source: Sendable {
        var name: String
        var data: Data
        var isPrintedOver = false
    }

    nonisolated private static func isBook(_ url: URL) -> Bool {
        url.pathExtension.localizedCaseInsensitiveCompare("pdf") == .orderedSame
    }

    /// The pictures of one file: the file itself, or those of its pages, called `name` and their page.
    @concurrent
    private static func sources(at url: URL, name: String) async -> [Source] {
        let isScoped = url.startAccessingSecurityScopedResource()
        defer { if isScoped { url.stopAccessingSecurityScopedResource() } }
        guard let data = try? Data(contentsOf: url) else { return [] }
        guard isBook(url) else {
            return [Source(name: name, data: data)]
        }
        let pictures = (try? await PdfMapPictures.read(data)) ?? []
        let perPage = Dictionary(grouping: pictures, by: \.page).mapValues(\.count)
        var onPage: [Int: Int] = [:]
        return pictures.map { picture in
            onPage[picture.page, default: 0] += 1
            var title = "\(name) \(picture.page)"
            if perPage[picture.page, default: 0] > 1 { title += " (\(onPage[picture.page, default: 1]))" }
            return Source(name: title, data: picture.data, isPrintedOver: picture.isPrintedOver)
        }
    }

    private func locate(_ sources: [Source], with locator: MapPictureLocator) async -> [MapAtlasPicture] {
        var found = [Located?](repeating: nil, count: sources.count)
        // One folder for each run, so a run that was cancelled does not write among the files of the next.
        let folder = URL.temporaryDirectory.appending(path: "MapAtlas-\(UUID().uuidString)", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        await withTaskGroup(of: (Int, Located?).self) { group in
            var next = 0
            func add() {
                guard next < sources.count else { return }
                let index = next
                let source = sources[index]
                next += 1
                group.addTask { (index, await Self.located(source, with: locator, folder: folder)) }
            }
            for _ in 0..<Self.parallelSearches { add() }
            for await (index, result) in group where !Task.isCancelled {
                found[index] = result
                completed += 1
                add()
            }
        }
        guard !Task.isCancelled else {
            try? FileManager.default.removeItem(at: folder)
            return []
        }
        self.folder = folder
        var pictures: [MapAtlasPicture] = []
        for (source, result) in zip(sources, found) {
            guard let result else {
                unreadable.append(source.name)
                continue
            }
            files[result.picture.id] = result.file
            thumbnails[result.picture.id] = result.thumbnail
            pictures.append(result.picture)
        }
        return pictures
    }

    private struct Located: Sendable {
        var picture: MapAtlasPicture
        var thumbnail: CGImage
        var file: URL
    }

    /// `nil` for data that is no picture.
    @concurrent
    private static func located(_ source: Source, with locator: MapPictureLocator, folder: URL) async -> Located? {
        guard let imageSource = CGImageSourceCreateWithData(source.data as CFData, nil),
              let properties = CGImageSourceCopyPropertiesAtIndex(imageSource, 0, nil) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? Int,
              let search = copy(of: imageSource, side: searchSide),
              // Made from the search copy, so the picture is decoded once.
              let thumbnail = scaled(search, side: thumbnailSide) else { return nil }
        let picture = MapAtlasPicture(
            name: source.name, pixelWidth: width, match: await locator.locate(search), isPrintedOver: source.isPrintedOver
        )
        let file = folder.appending(path: picture.id.uuidString)
        guard (try? source.data.write(to: file)) != nil else { return nil }
        return Located(picture: picture, thumbnail: thumbnail, file: file)
    }

    nonisolated private static func scaled(_ image: CGImage, side: Int) -> CGImage? {
        let factor = min(1, Double(side) / Double(max(image.width, image.height, 1)))
        let width = max(1, Int((Double(image.width) * factor).rounded()))
        let height = max(1, Int((Double(image.height) * factor).rounded()))
        guard let context = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }
        context.interpolationQuality = .high
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        return context.makeImage()
    }

    /// The picture upright, its longer side at most `side` pixels.
    nonisolated private static func copy(of source: CGImageSource, side: Int) -> CGImage? {
        CGImageSourceCreateThumbnailAtIndex(source, 0, [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: side
        ] as CFDictionary)
    }
}

#endif
