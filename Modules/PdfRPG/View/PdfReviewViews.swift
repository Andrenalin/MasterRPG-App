// @copyright André Trettin

#if !os(tvOS)

import CoreGraphics
import CoreRPG
import GeneratorRPG
import SwiftUI

// The pieces the screens of the imports from a PDF share (Adventure, Rule): the page with its marked places, zoom, the
// panel that holds the page next to an editor on iOS, the page that is being read and the header.

/// A place on a page of the PDF, in PDF coordinates (the origin is at the bottom left).
public struct PdfPageArea: Sendable, Hashable {
    public var page: Int
    public var rect: CGRect

    public init(page: Int, rect: CGRect) {
        self.page = page
        self.rect = rect
    }
}

// MARK: - Page

/// Shows `content` so it can be zoomed with a pinch (a trackpad pinch on the Mac), moved with a drag while it is zoomed, and
/// zoomed in and out with a double tap. The content keeps what it draws over itself (the marked places of a page) in place.
public struct PdfZoomView<Content: View>: View {
    public init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    private let content: Content

    @State private var zoom = 1.0
    @State private var offset = CGSize.zero
    @GestureState private var pinch = 1.0
    @GestureState private var drag = CGSize.zero

    private static var maximumZoom: Double { 6 }
    private static var doubleTapZoom: Double { 2.5 }

    public var body: some View {
        GeometryReader { proxy in
            let size = proxy.size
            let currentZoom = Self.clamped(zoom * pinch)
            let currentOffset = Self.clamped(
                CGSize(width: offset.width + drag.width, height: offset.height + drag.height), zoom: currentZoom, in: size
            )
            content
                .frame(width: size.width, height: size.height)
                .scaleEffect(currentZoom)
                .offset(currentOffset)
                .frame(width: size.width, height: size.height)
                .clipped()
                .contentShape(.rect)
                .gesture(
                    MagnifyGesture()
                        .updating($pinch) { value, state, _ in state = value.magnification }
                        .onEnded { value in
                            zoom = Self.clamped(zoom * value.magnification)
                            offset = Self.clamped(offset, zoom: zoom, in: size)
                        }
                        .simultaneously(
                            with: DragGesture()
                                .updating($drag) { value, state, _ in state = zoom > 1 ? value.translation : .zero }
                                .onEnded { value in
                                    guard zoom > 1 else { return }
                                    offset = Self.clamped(
                                        CGSize(width: offset.width + value.translation.width, height: offset.height + value.translation.height),
                                        zoom: zoom, in: size
                                    )
                                }
                        )
                )
                .onTapGesture(count: 2) {
                    withAnimation(.smooth) {
                        zoom = zoom > 1 ? 1 : Self.doubleTapZoom
                        offset = .zero
                    }
                }
                .accessibilityAction(named: Text("Zoom in", bundle: .module)) {
                    zoom = Self.clamped(zoom * 1.5)
                }
                .accessibilityAction(named: Text("Zoom out", bundle: .module)) {
                    zoom = Self.clamped(zoom / 1.5)
                    offset = Self.clamped(offset, zoom: zoom, in: size)
                }
        }
    }

    /// 1...maximum: the content is never smaller than the view.
    static func clamped(_ zoom: Double) -> Double {
        min(max(zoom, 1), maximumZoom)
    }

    /// The offset that keeps the zoomed content over the whole view.
    static func clamped(_ offset: CGSize, zoom: Double, in size: CGSize) -> CGSize {
        let limitX = size.width * (zoom - 1) / 2
        let limitY = size.height * (zoom - 1) / 2
        return CGSize(width: min(max(offset.width, -limitX), limitX), height: min(max(offset.height, -limitY), limitY))
    }
}

/// A page as a picture, with the places that were found on it.
public struct PdfReviewPageView: View {
    public init(snapshot: PdfPageSnapshot?, areas: [PdfPageArea], highlighted: [PdfPageArea] = []) {
        self.snapshot = snapshot
        self.areas = areas
        self.highlighted = highlighted
    }

    private let snapshot: PdfPageSnapshot?
    private let areas: [PdfPageArea]
    /// The place of the entry selected in the editor: marked on top of the places of the item.
    private let highlighted: [PdfPageArea]

    public var body: some View {
        if let snapshot {
            Image(decorative: snapshot.image, scale: 1)
                .resizable()
                .scaledToFit()
                .overlay {
                    PdfAreasOverlay(areas: areas, pageSize: snapshot.size, pageOrigin: snapshot.origin)
                }
                .overlay {
                    PdfAreasOverlay(areas: highlighted, pageSize: snapshot.size, pageOrigin: snapshot.origin, isHighlight: true)
                }
                .accessibilityLabel(Text("PDF page", bundle: .module))
                .accessibilityValue(Text("^[\(PdfAreasOverlay.unique(areas + highlighted).count) marked place](inflect: true)", bundle: .module))
        } else {
            ProgressView()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

/// Marks places of a page. The rectangles are in PDF points, the origin at the bottom left.
public struct PdfAreasOverlay: View {
    public init(areas: [PdfPageArea], pageSize: CGSize, pageOrigin: CGPoint = .zero, isHighlight: Bool = false) {
        self.areas = areas
        self.pageSize = pageSize
        self.pageOrigin = pageOrigin
        self.isHighlight = isHighlight
    }

    private let areas: [PdfPageArea]
    private let pageSize: CGSize
    private let pageOrigin: CGPoint
    /// The place of the selected entry: a firmer mark in another color than the places of the item.
    private let isHighlight: Bool

    public var body: some View {
        GeometryReader { proxy in
            // Two equal places draw one mark: the area is its own identity.
            ForEach(Self.unique(areas), id: \.self) { area in
                let frame = Self.frame(of: area.rect, pageSize: pageSize, pageOrigin: pageOrigin, in: proxy.size)
                Rectangle()
                    .fill(isHighlight ? AnyShapeStyle(Color.orange.opacity(0.4)) : AnyShapeStyle(.tint.opacity(0.25)))
                    .overlay { Rectangle().stroke(isHighlight ? AnyShapeStyle(Color.orange) : AnyShapeStyle(.tint), lineWidth: isHighlight ? 3 : 1) }
                    .frame(width: frame.width, height: frame.height)
                    .position(x: frame.midX, y: frame.midY)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    /// `areas` without a place that comes twice, in their order.
    public static func unique(_ areas: [PdfPageArea]) -> [PdfPageArea] {
        var seen = Set<PdfPageArea>()
        return areas.filter { seen.insert($0).inserted }
    }

    /// `rect` of a page of `pageSize` points that starts at `pageOrigin`, as drawn in a view of `size`.
    public static func frame(of rect: CGRect, pageSize: CGSize, pageOrigin: CGPoint = .zero, in size: CGSize) -> CGRect {
        guard pageSize.width > 0, pageSize.height > 0 else { return .zero }
        let scaleX = size.width / pageSize.width
        let scaleY = size.height / pageSize.height
        return CGRect(
            x: (rect.minX - pageOrigin.x) * scaleX,
            y: (pageSize.height - (rect.maxY - pageOrigin.y)) * scaleY,
            width: rect.width * scaleX,
            height: rect.height * scaleY
        )
    }
}

/// The pages of an item that is on more than one: the user chooses which one is shown, each with the places of the item on it.
public struct PdfPagePicker: View {
    public init(pages: [Int], shownPage: Int?, onSelect: @escaping @MainActor (Int) async -> Void) {
        self.pages = pages
        self.shownPage = shownPage
        self.onSelect = onSelect
    }

    private let pages: [Int]
    private let shownPage: Int?
    private let onSelect: @MainActor (Int) async -> Void

    /// The page picked and not shown yet.
    @State private var requestedPage: Int?

    private var selection: Binding<Int> {
        Binding {
            requestedPage ?? shownPage ?? pages.first ?? 1
        } set: { page in
            requestedPage = page
        }
    }

    public var body: some View {
        if pages.count > 1 {
            Picker(selection: selection) {
                ForEach(pages, id: \.self) { page in
                    Text("Page \(page)", bundle: .module).tag(page)
                }
            } label: {
                Text("PDF page", bundle: .module)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .padding()
            // Another pick cancels the render of the one before.
            .task(id: requestedPage) {
                guard let page = requestedPage else { return }
                await onSelect(page)
                if !Task.isCancelled { requestedPage = nil }
            }
        }
    }
}

// MARK: - Side panel

/// Where the page of the PDF is placed on iOS.
public enum PdfSidePanelLayout {
    /// A compact width: the bottom. A regular width with a compact height (a big iPhone turned): the trailing edge. A regular
    /// width and height (an iPad): the bottom while the screen is narrower than high, else the trailing edge.
    public static func edge(isCompactWidth: Bool, isCompactHeight: Bool, size: CGSize) -> Edge {
        if isCompactWidth { return .bottom }
        if isCompactHeight { return .trailing }
        return size.width < size.height ? .bottom : .trailing
    }
}

public enum PdfSidePanelSizes {
    public static let maximumFraction: CGFloat = 0.75

    public static func defaultFraction(for edge: Edge) -> CGFloat {
        edge == .bottom ? 0.4 : 0.5
    }

    public static func minimumFraction(for edge: Edge) -> CGFloat {
        edge == .bottom ? 0.15 : 0.25
    }

    public static func clamped(_ fraction: CGFloat, at edge: Edge) -> CGFloat {
        min(max(fraction, minimumFraction(for: edge)), maximumFraction)
    }
}

#if os(iOS)
/// The page of the PDF as a panel at the bottom or the trailing edge (`edge`), drawn like the panels of the game screen: a thin
/// material with rounded corners on the side of the editor and a shadow, a grabber on that side that resizes it (a double tap
/// sets the size back), and a safe-area inset of its size, so the editor beside it scrolls clear of it. Both insets are always
/// on the view, only one has content, so the editor keeps its identity when the device turns.
public struct PdfSidePanelModifier<Panel: View>: ViewModifier {
    public init(isShown: Bool, edge: Edge, @ViewBuilder panel: @escaping () -> Panel) {
        self.isShown = isShown
        self.edge = edge
        self.panel = panel
    }

    private let isShown: Bool
    /// `.bottom` or `.trailing`.
    private let edge: Edge
    private let panel: () -> Panel

    /// The size of the panel along its axis as a part of the size of the screen, for each edge.
    @State private var bottomFraction = PdfSidePanelSizes.defaultFraction(for: .bottom)
    @State private var trailingFraction = PdfSidePanelSizes.defaultFraction(for: .trailing)
    @State private var containerSize = CGSize.zero

    public func body(content: Content) -> some View {
        content
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if isShown, edge == .bottom {
                    PdfSizedSidePanel(edge: .bottom, containerSize: containerSize, fraction: $bottomFraction, content: panel)
                        .transition(.move(edge: .bottom))
                }
            }
            .safeAreaInset(edge: .trailing, spacing: 0) {
                if isShown, edge == .trailing {
                    PdfSizedSidePanel(edge: .trailing, containerSize: containerSize, fraction: $trailingFraction, content: panel)
                        .transition(.move(edge: .trailing))
                }
            }
            .onGeometryChange(for: CGSize.self) { proxy in
                proxy.size
            } action: { size in
                containerSize = size
            }
    }
}

/// The panel at its part of the screen: the height for the bottom edge, the width for the trailing one.
private struct PdfSizedSidePanel<Content: View>: View {
    let edge: Edge
    let containerSize: CGSize
    @Binding var fraction: CGFloat
    let content: () -> Content

    var body: some View {
        let extent = edge == .bottom ? containerSize.height : containerSize.width
        PdfSidePanel(
            edge: edge,
            length: extent * fraction,
            onResize: { length in
                guard extent > 0 else { return }
                fraction = PdfSidePanelSizes.clamped(length / extent, at: edge)
            },
            onReset: { fraction = PdfSidePanelSizes.defaultFraction(for: edge) },
            content: content
        )
    }
}

struct PdfSidePanel<Content: View>: View {
    /// `.bottom` or `.trailing`.
    let edge: Edge
    /// The height of a bottom panel, the width of a trailing one.
    let length: CGFloat
    let onResize: (CGFloat) -> Void
    let onReset: () -> Void
    @ViewBuilder let content: () -> Content

    private var isBottom: Bool { edge == .bottom }

    /// Rounded on the side of the editor only.
    private var shape: UnevenRoundedRectangle {
        UnevenRoundedRectangle(
            topLeadingRadius: 14,
            bottomLeadingRadius: isBottom ? 0 : 14,
            bottomTrailingRadius: 0,
            topTrailingRadius: isBottom ? 14 : 0
        )
    }

    var body: some View {
        content()
            // Clear of the grabber on the editor side.
            .padding(isBottom ? .top : .leading, PanelResizeHandle.edgeReservation)
            .frame(width: isBottom ? nil : length, height: isBottom ? length : nil)
            .clipShape(shape)
            // The material goes on under the home indicator and the trailing safe area.
            .background {
                shape
                    .fill(.ultraThinMaterial)
                    .ignoresSafeArea(edges: isBottom ? [.bottom] : [.bottom, .trailing])
                    .shadow(radius: 8)
            }
            .overlay(alignment: isBottom ? .top : .leading) {
                PdfSidePanelHandle(edge: edge, length: length, onChange: onResize, onReset: onReset)
            }
    }
}

/// The grabber of the panel: a short, slim capsule just inside the edge toward the editor, in the quiet tint of the grabbers of
/// the game screen, firmer while it is dragged. Dragging it toward the editor makes the panel larger.
struct PdfSidePanelHandle: View {
    /// `.bottom` or `.trailing`.
    let edge: Edge
    let length: CGFloat
    let onChange: (CGFloat) -> Void
    let onReset: () -> Void

    @Environment(\.layoutDirection) private var layoutDirection

    var body: some View {
        // The handle of the game screen's panels, so the grabber, its pointer and its accessibility are the same. Dragging toward
        // the editor makes the panel larger: up for the bottom edge, toward the leading edge (left, or right when the layout is
        // right to left) for the trailing one.
        PanelResizeHandle(
            axis: edge == .bottom ? .vertical : .horizontal,
            value: length,
            direction: edge == .trailing && layoutDirection == .rightToLeft ? 1 : -1,
            onChange: onChange,
            onReset: onReset
        )
    }
}
#else
public struct PdfSidePanelModifier<Panel: View>: ViewModifier {
    public init(isShown: Bool, edge: Edge, @ViewBuilder panel: @escaping () -> Panel) {}

    public func body(content: Content) -> some View {
        content
    }
}
#endif

// MARK: - Reading

/// The page that is read, with a light that sweeps over it. A new page pushes the old one out; the page of a saved item has the
/// place of the item marked.
public struct PdfScanPageView: View {
    public init(snapshot: PdfPageSnapshot?, page: Int?, areas: [PdfPageArea], isScanning: Bool) {
        self.snapshot = snapshot
        self.page = page
        self.areas = areas
        self.isScanning = isScanning
    }

    private let snapshot: PdfPageSnapshot?
    private let page: Int?
    private let areas: [PdfPageArea]
    private let isScanning: Bool

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public var body: some View {
        VStack {
            ZStack {
                if let snapshot, let page {
                    Image(decorative: snapshot.image, scale: 1)
                        .resizable()
                        .scaledToFit()
                        .overlay {
                            PdfAreasOverlay(areas: areas, pageSize: snapshot.size, pageOrigin: snapshot.origin)
                        }
                        .overlay {
                            if isScanning, !reduceMotion {
                                PdfScanLightView()
                            }
                        }
                        .clipShape(.rect(cornerRadius: 8))
                        .shadow(radius: 12)
                        .id(page)
                        .transition(reduceMotion ? .opacity : .asymmetric(
                            insertion: .move(edge: .trailing).combined(with: .opacity),
                            removal: .move(edge: .leading).combined(with: .opacity)
                        ))
                        .accessibilityLabel(Text("PDF page", bundle: .module))
                } else {
                    Image(systemName: "doc.text.magnifyingglass")
                        .font(.largeTitle)
                        .foregroundStyle(.secondary)
                        .symbolEffect(.pulse)
                        .accessibilityHidden(true)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .clipped()
            .animation(.smooth, value: page)
            if let page {
                Text("Page \(page)", bundle: .module)
                    .font(.headline.monospacedDigit())
                    .contentTransition(.numericText(value: Double(page)))
                    .animation(.smooth, value: page)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// A soft band that moves from the top of the page to its bottom and back.
struct PdfScanLightView: View {
    var body: some View {
        GeometryReader { proxy in
            PhaseAnimator([false, true]) { atBottom in
                LinearGradient(
                    colors: [.clear, Color.accentColor.opacity(0.5), .clear], startPoint: .top, endPoint: .bottom
                )
                .frame(height: proxy.size.height * 0.2)
                .offset(y: atBottom ? proxy.size.height * 0.8 : 0)
            } animation: { _ in
                .easeInOut(duration: 1.5)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// A big icon, a title and a line under it. The start of the flow, the run and the failure use it.
public struct PdfImportHeaderView: View {
    public init(systemImage: String, tint: Color, title: Text, subtitle: Text) {
        self.systemImage = systemImage
        self.tint = tint
        self.title = title
        self.subtitle = subtitle
    }

    private let systemImage: String
    private let tint: Color
    private let title: Text
    private let subtitle: Text

    public var body: some View {
        HStack {
            Image(systemName: systemImage)
                .font(.largeTitle)
                .foregroundStyle(tint)
                .contentTransition(.symbolEffect(.replace))
                .symbolEffect(.bounce, value: systemImage)
                .accessibilityHidden(true)
            VStack(alignment: .leading) {
                title
                    .font(.title2.bold())
                    .lineLimit(2)
                subtitle
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            Spacer()
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }
}

#endif
