// @copyright André Trettin

import CoreRPG
import SwiftUI
#if canImport(PDFKit)
import PDFKit
#endif
import UniformTypeIdentifiers

/// Picks the picture of the map behind a frame: a picture file, or a page of a PDF, or a part of it.
struct MapDrilldownPictures: ViewModifier {
    @Bindable var model: MapDrilldownModel

    func body(content: Content) -> some View {
#if os(tvOS)
        content
#else
        content
            // A flag of its own: a state derived from the model would open the file dialog again while the chosen file
            // is read, and after the pages of a PDF are left.
            .onChange(of: model.picturing != nil) { _, isPicturing in
                if isPicturing { isImporting = true }
            }
            .fileImporter(isPresented: $isImporting, allowedContentTypes: [.image, .pdf], allowsMultipleSelection: false) { result in
                guard case let .success(urls) = result, let url = urls.first else {
                    model.picturing = nil
                    return
                }
                read(url)
            } onCancellation: {
                model.picturing = nil
            }
            .sheet(item: $picked) {
                model.picturing = nil
            } content: { file in
                MapPdfPageView(file: file) { data, name in
                    // Taken now: closing the sheet ends the picking.
                    let picturing = model.picturing
                    picked = nil
                    Task { await model.addPictureMap(data, name: name, for: picturing) }
                }
            }
#endif
    }

#if !os(tvOS)
    @State private var picked: MapPictureFile?

    @State private var isImporting = false

    private func read(_ url: URL) {
        let name = url.deletingPathExtension().lastPathComponent
        Task {
            guard let data = await MapPictureFile.data(at: url) else {
                model.picturing = nil
                model.failure = .unreadable
                return
            }
            if url.pathExtension.localizedCaseInsensitiveCompare("pdf") == .orderedSame {
                picked = MapPictureFile(data: data, name: name)
            } else {
                await model.addPictureMap(data, name: name)
            }
        }
    }
#endif
}

#if !os(tvOS)
/// A PDF a page is picked from.
struct MapPictureFile: Identifiable {
    var id = UUID()
    var data: Data
    var name: String

    /// The content of a file the user picked, read off the main actor.
    @concurrent
    static func data(at url: URL) async -> Data? {
        let isScoped = url.startAccessingSecurityScopedResource()
        defer { if isScoped { url.stopAccessingSecurityScopedResource() } }
        return try? Data(contentsOf: url)
    }
}

/// The pages of a PDF, then the chosen page, on which a part can be marked: a page often holds two maps, or text besides.
private struct MapPdfPageView: View {
    let file: MapPictureFile
    let picked: (Data, String) -> Void

    init(file: MapPictureFile, picked: @escaping (Data, String) -> Void) {
        self.file = file
        self.picked = picked
        _renderer = State(initialValue: MapPdfRenderer(data: file.data))
    }

    @Environment(\.dismiss) private var dismiss
    @State private var renderer: MapPdfRenderer
    /// `nil` until the file is read; zero for a locked or damaged one.
    @State private var pageCount: Int?
    @State private var rendering: Task<Void, Never>?
    @State private var page: Int?
    @State private var preview: CGImage?
    /// The marked part, in fractions of the page.
    @State private var part: CGRect?
    @State private var isWorking = false

    var body: some View {
        NavigationStack {
            Group {
                if let page, let preview {
                    MapPdfCropView(image: preview, part: $part)
                        .navigationTitle(Text("Page \(page + 1)", bundle: .module))
                        .toolbar {
                            ToolbarItem(placement: .confirmationAction) {
                                Button {
                                    use(page)
                                } label: {
                                    if part == nil {
                                        Text("Use Whole Page", bundle: .module)
                                    } else {
                                        Text("Use Marked Part", bundle: .module)
                                    }
                                }
                                .disabled(isWorking)
                            }
                        }
                } else {
                    Group {
                        if pageCount == 0 {
                            ContentUnavailableView {
                                Label {
                                    Text("This PDF cannot be read.", bundle: .module)
                                } icon: {
                                    Image(systemName: "lock.doc")
                                }
                            }
                        } else {
                            ScrollView {
                                LazyVGrid(columns: [GridItem(.adaptive(minimum: 120))]) {
                                    ForEach(0..<(pageCount ?? 0), id: \.self) { index in
                                        MapPdfThumbnail(renderer: renderer, index: index) {
                                            show(index)
                                        }
                                    }
                                }
                                .padding()
                            }
                        }
                    }
                    .navigationTitle(Text("Choose a Page", bundle: .module))
                }
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(role: .cancel) {
                        if page == nil {
                            dismiss()
                        } else {
                            rendering?.cancel()
                            isWorking = false
                            page = nil
                            part = nil
                        }
                    } label: {
                        Text("Cancel", bundle: .module)
                    }
                }
            }
        }
#if os(macOS)
        .frame(minWidth: 560, minHeight: 620)
#endif
        .task {
            pageCount = await renderer.pageCount
        }
        // A sheet that was closed while a page was drawn makes no map.
        .onDisappear {
            rendering?.cancel()
        }
    }

    private func show(_ index: Int) {
        Task {
            preview = await renderer.image(page: index, longerSide: 1600)
            page = index
        }
    }

    private func use(_ page: Int) {
        isWorking = true
        rendering = Task {
            guard let data = await renderer.jpeg(page: page, part: part), !Task.isCancelled else {
                isWorking = false
                return
            }
            picked(data, "\(file.name) \(page + 1)")
        }
    }
}

private struct MapPdfThumbnail: View {
    let renderer: MapPdfRenderer
    let index: Int
    let show: () -> Void

    @State private var image: CGImage?

    var body: some View {
        Button(action: show) {
            VStack {
                if let image {
                    Image(decorative: image, scale: 1)
                        .resizable()
                        .scaledToFit()
                } else {
                    ProgressView()
                }
                Text("Page \(index + 1)", bundle: .module)
                    .font(.caption)
            }
        }
        .buttonStyle(.plain)
        .task {
            image = await renderer.image(page: index, longerSide: 300)
        }
    }
}

/// The page with a frame that is dragged over the part to use.
private struct MapPdfCropView: View {
    let image: CGImage
    @Binding var part: CGRect?

    var body: some View {
        Image(decorative: image, scale: 1)
            .resizable()
            .scaledToFit()
            .overlay {
                GeometryReader { proxy in
                    ZStack(alignment: .topLeading) {
                        Color.clear
                            .contentShape(.rect)
                        if let part {
                            Rectangle()
                                .strokeBorder(Color.accentColor, lineWidth: 2)
                                .background(Color.accentColor.opacity(0.15))
                                .frame(width: part.width * proxy.size.width, height: part.height * proxy.size.height)
                                .offset(x: part.minX * proxy.size.width, y: part.minY * proxy.size.height)
                                .allowsHitTesting(false)
                        }
                    }
                    .gesture(
                        DragGesture(minimumDistance: 4)
                            .onChanged { value in
                                part = Self.part(from: value.startLocation, to: value.location, in: proxy.size)
                            }
                    )
                }
            }
            .padding()
    }

    private static func part(from start: CGPoint, to end: CGPoint, in size: CGSize) -> CGRect? {
        guard size.width > 0, size.height > 0 else { return nil }
        let rect = CGRect(
            x: min(start.x, end.x) / size.width, y: min(start.y, end.y) / size.height,
            width: abs(end.x - start.x) / size.width, height: abs(end.y - start.y) / size.height
        ).intersection(CGRect(x: 0, y: 0, width: 1, height: 1))
        return rect.width > 0.02 && rect.height > 0.02 ? rect : nil
    }
}

/// Draws the pages of one PDF, one after another. The file is parsed once for all its pictures.
actor MapPdfRenderer {
    /// The longer side of the picture of a map taken from a PDF.
    static let mapSide = 4000.0

    private let data: Data
    private lazy var document = PDFDocument(data: data)

    init(data: Data) {
        self.data = data
    }

    /// Zero for a file that is locked or no PDF.
    var pageCount: Int {
        guard let document, !document.isLocked else { return 0 }
        return document.pageCount
    }

    func image(page index: Int, longerSide: Double) -> CGImage? {
        render(page: index, longerSide: longerSide)
    }

    /// The page, or a part of it, as the picture of a map.
    func jpeg(page index: Int, part: CGRect?) -> Data? {
        // A part is drawn larger, so that it stays sharp, without the whole page growing beyond what memory holds.
        let share = part.map { max($0.width, $0.height) } ?? 1
        let side = min(Self.mapSide / max(share, 0.1), Self.mapSide * 1.75)
        guard var image = render(page: index, longerSide: side) else { return nil }
        if let part {
            let pixels = CGRect(
                x: part.minX * Double(image.width), y: part.minY * Double(image.height),
                width: part.width * Double(image.width), height: part.height * Double(image.height)
            )
            guard let cut = image.cropping(to: pixels.integral) else { return nil }
            image = cut
        }
        let result = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(result, UTType.jpeg.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(destination, image, [kCGImageDestinationLossyCompressionQuality: 0.85] as CFDictionary)
        return CGImageDestinationFinalize(destination) ? result as Data : nil
    }

    private func render(page index: Int, longerSide: Double) -> CGImage? {
        guard let page = document?.page(at: index) else { return nil }
        let box = page.bounds(for: .cropBox)
        // A page turned by a quarter is as wide as its box is high.
        let size = page.rotation % 180 == 0 ? box.size : CGSize(width: box.height, height: box.width)
        guard size.width > 0, size.height > 0 else { return nil }
        let scale = longerSide / max(size.width, size.height)
        let width = Int((size.width * scale).rounded())
        let height = Int((size.height * scale).rounded())
        guard let context = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
        ) else { return nil }
        context.setFillColor(red: 1, green: 1, blue: 1, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        context.scaleBy(x: scale, y: scale)
        page.draw(with: .cropBox, to: context)
        return context.makeImage()
    }
}
#endif
