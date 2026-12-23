// @copyright André Trettin

#if !os(tvOS)

import CoreRPG
import GeneratorRPG
import PdfRPG
import SwiftUI

/// The part of the import flow that runs while the PDF is read and saved: the page that is being read with a scanner over it,
/// the bar, the numbers that grow with what the PDF shows, the pictures as they are taken, and each item as it is saved.
struct AdventurePdfExtractionView: View {
    let model: AdventurePdfImportModel

#if os(iOS)
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
#endif

    var body: some View {
        GeometryReader { proxy in
            layout {
                PdfScanPageView(
                    snapshot: model.scanSnapshot, page: model.scanPage, areas: model.scanAreas, isScanning: !model.isCompleted
                )
                // Above the data the page takes a third of the height, so the list of what is saved has room.
                .frame(maxHeight: isCompact ? proxy.size.height / 3 : .infinity)
                AdventurePdfExtractionInfoView(model: model)
            }
        }
        .scenePadding()
    }

    /// Compact width: the page above, the data below. Otherwise: page left, data right.
    private var layout: AnyLayout {
        isCompact ? AnyLayout(VStackLayout()) : AnyLayout(HStackLayout())
    }

    private var isCompact: Bool {
#if os(iOS)
        horizontalSizeClass == .compact
#else
        false
#endif
    }
}

/// The right (or lower) half: header, bar, numbers and what is live.
struct AdventurePdfExtractionInfoView: View {
    let model: AdventurePdfImportModel

    var body: some View {
        VStack(alignment: .leading) {
            PdfImportHeaderView(
                systemImage: model.isCompleted ? "checkmark.seal.fill" : "doc.richtext",
                tint: model.isCompleted ? .green : .accentColor,
                title: Text(verbatim: model.pdfTitle),
                subtitle: Text("New Adventure from PDF", bundle: .module)
            )
            ProgressView(value: model.fractionCompleted) {
                Text(model.stepTitle)
                    .contentTransition(.interpolate)
            } currentValueLabel: {
                if let detail = model.detail {
                    Text(detail)
                        .contentTransition(.numericText())
                }
            }
            .animation(.smooth, value: model.fractionCompleted)
            .animation(.smooth, value: model.stepTitle)
            AdventurePdfFindingTilesView(findings: model.findings)
            AdventurePdfLiveView(model: model)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }
}

// MARK: - Numbers

/// What the PDF has shown so far, as numbers that count up. A number appears when there is something to count.
struct AdventurePdfFindingTilesView: View {
    let findings: AdventurePdfFindings

    @ScaledMetric private var tileWidth: CGFloat = 90

    struct Tile: Identifiable {
        let id: String
        let systemImage: String
        let color: Color
        let count: Int
        let title: Text
    }

    var body: some View {
        ScrollView(.horizontal) {
            HStack {
                ForEach(tiles) { tile in
                    VStack {
                        Image(systemName: tile.systemImage)
                            .foregroundStyle(tile.color)
                            .symbolEffect(.bounce, value: tile.count)
                        Text(tile.count, format: .number)
                            .font(.title3.bold().monospacedDigit())
                            .contentTransition(.numericText(value: Double(tile.count)))
                        tile.title
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    .padding()
                    .frame(minWidth: tileWidth)
                    .background(tile.color.opacity(0.12), in: .rect(cornerRadius: 12))
                    .transition(.scale.combined(with: .opacity))
                    .accessibilityElement(children: .combine)
                }
            }
        }
        .scrollIndicators(.hidden)
        .animation(.smooth, value: findings)
    }

    private var tiles: [Tile] {
        let all = [
            Tile(id: "pages", systemImage: "doc.on.doc", color: .gray, count: findings.pages, title: Text("Pages", bundle: .module)),
            Tile(id: "words", systemImage: "text.alignleft", color: .teal, count: findings.words, title: Text("Words", bundle: .module)),
            Tile(
                id: "pictures", systemImage: AdventureReviewItem.Kind.photo.systemImage, color: AdventureReviewItem.Kind.photo.color,
                count: findings.pictures, title: Text("Pictures", bundle: .module)
            ),
            Tile(
                id: "sections", systemImage: AdventureReviewItem.Kind.entry.systemImage, color: AdventureReviewItem.Kind.entry.color,
                count: findings.sections, title: Text("Sections", bundle: .module)
            ),
            Tile(
                id: "maps", systemImage: AdventureReviewItem.Kind.map.systemImage, color: AdventureReviewItem.Kind.map.color,
                count: findings.maps, title: AdventureReviewItem.Kind.map.titleText
            ),
            Tile(
                id: "characters", systemImage: AdventureReviewItem.Kind.character.systemImage,
                color: AdventureReviewItem.Kind.character.color, count: findings.characters,
                title: AdventureReviewItem.Kind.character.titleText
            ),
            Tile(
                id: "tables", systemImage: AdventureReviewItem.Kind.table.systemImage, color: AdventureReviewItem.Kind.table.color,
                count: findings.tables, title: AdventureReviewItem.Kind.table.titleText
            )
        ]
        return all.filter { $0.count > 0 }
    }
}

extension AdventureReviewItem.Kind {
    /// `title` as a view, for the places that compose texts.
    var titleText: Text { Text(title) }
}

// MARK: - Live

/// What shows the work: the line Vision read from a picture, the pictures taken from the PDF, or, once the saving has begun,
/// each item as it is made.
struct AdventurePdfLiveView: View {
    let model: AdventurePdfImportModel

    var body: some View {
        VStack(alignment: .leading) {
            if !model.madeItems.isEmpty {
                AdventurePdfMadeItemsView(items: model.madeItems)
                    .transition(.opacity)
            } else {
                if model.progress?.step == .readingImageText, let recognized = model.recognizedText {
                    AdventurePdfRecognizedTextView(text: recognized.text, page: recognized.page)
                }
                if !model.thumbnails.isEmpty {
                    AdventurePdfThumbnailStripView(thumbnails: model.thumbnails)
                        .transition(.opacity)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .animation(.smooth, value: model.madeItems.isEmpty)
        .animation(.smooth, value: model.thumbnails.isEmpty)
    }
}

/// The longest line Vision found on the last page that has text in its pictures.
struct AdventurePdfRecognizedTextView: View {
    let text: String
    let page: Int

    var body: some View {
        Label {
            VStack(alignment: .leading) {
                Text(text)
                    .lineLimit(2)
                Text("Found in a picture on page \(page)", bundle: .module)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        } icon: {
            Image(systemName: "text.viewfinder")
                .foregroundStyle(Color.accentColor)
                .symbolEffect(.pulse)
        }
        .padding()
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.fill.tertiary, in: .rect(cornerRadius: 12))
        .id(text)
        .transition(.blurReplace)
        .animation(.smooth, value: text)
    }
}

/// The pictures taken from the PDF, the newest at the end.
struct AdventurePdfThumbnailStripView: View {
    let thumbnails: [AdventurePdfThumbnail]

    @ScaledMetric private var side: CGFloat = 72

    var body: some View {
        VStack(alignment: .leading) {
            Text("Pictures taken", bundle: .module)
                .font(.caption)
                .foregroundStyle(.secondary)
            ScrollViewReader { proxy in
                ScrollView(.horizontal) {
                    LazyHStack {
                        ForEach(thumbnails) { thumbnail in
                            Image(decorative: thumbnail.image, scale: 1)
                                .resizable()
                                .scaledToFill()
                                .frame(width: side, height: side)
                                .clipShape(.rect(cornerRadius: 8))
                                .id(thumbnail.id)
                                .transition(.scale.combined(with: .opacity))
                        }
                    }
                    .animation(.smooth, value: thumbnails.count)
                }
                .scrollIndicators(.hidden)
                .frame(height: side)
                .onChange(of: thumbnails.last?.id) { _, id in
                    guard let id else { return }
                    withAnimation(.smooth) { proxy.scrollTo(id, anchor: .trailing) }
                }
            }
        }
    }
}

/// What was saved, the newest at the bottom, with the icon of its type.
struct AdventurePdfMadeItemsView: View {
    let items: [AdventureReviewItem]

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading) {
                    ForEach(items) { item in
                        AdventurePdfMadeItemRow(item: item)
                            .id(item.id)
                            .transition(.move(edge: .bottom).combined(with: .opacity))
                    }
                }
                .animation(.smooth, value: items.count)
            }
            .scrollIndicators(.hidden)
            .onChange(of: items.last?.id) { _, id in
                guard let id else { return }
                withAnimation(.smooth) { proxy.scrollTo(id, anchor: .bottom) }
            }
        }
    }
}

struct AdventurePdfMadeItemRow: View {
    let item: AdventureReviewItem

    @State private var hasAppeared = false

    var body: some View {
        HStack {
            Image(systemName: item.kind.systemImage)
                .foregroundStyle(item.kind.color)
                .symbolEffect(.bounce, value: hasAppeared)
                .accessibilityHidden(true)
            VStack(alignment: .leading) {
                Text(item.name)
                    .lineLimit(1)
                Text(item.kind == .entry ? item.kind.title : item.kind.singularTitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            if item.kind != .entry {
                Text("Page \(item.page)", bundle: .module)
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
        }
        .padding()
        .background(item.kind.color.opacity(0.12), in: .rect(cornerRadius: 12))
        .onAppear { hasAppeared = true }
        .accessibilityElement(children: .combine)
    }
}

#endif
