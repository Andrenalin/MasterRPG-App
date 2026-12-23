// @copyright André Trettin

#if !os(tvOS)

import CoreRPG
import PdfRPG
import SwiftUI

/// The part of the import flow that runs while the PDF is read and saved: the page that is being read with a scanner over it,
/// the bar, the numbers and each item as it is saved.
struct RulePdfExtractionView: View {
    let model: RulePdfImportModel

#if os(iOS)
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
#endif

    var body: some View {
        GeometryReader { proxy in
            layout {
                PdfScanPageView(snapshot: model.scanSnapshot, page: model.scanPage, areas: model.scanAreas, isScanning: !model.isCompleted)
                    // Above the data the page takes a third of the height, so the list of what is saved has room.
                    .frame(maxHeight: isCompact ? proxy.size.height / 3 : .infinity)
                RulePdfExtractionInfoView(model: model)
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

private struct RulePdfExtractionInfoView: View {
    let model: RulePdfImportModel

    var body: some View {
        VStack(alignment: .leading) {
            PdfImportHeaderView(
                systemImage: model.isCompleted ? "checkmark.seal.fill" : "doc.richtext",
                tint: model.isCompleted ? .green : .accentColor,
                title: Text(verbatim: model.pdfTitle),
                subtitle: Text("New Rule from PDF", bundle: .module)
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
            RulePdfFindingsView(findings: model.findings)
            RulePdfMadeItemsView(items: model.madeItems, describingId: model.describingItemId)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }
}

/// What the PDF has shown so far, as numbers that count up. A number appears when there is something to count.
private struct RulePdfFindingsView: View {
    let findings: RulePdfFindings

    var body: some View {
        // Five numbers do not fit side by side on a narrow screen.
        ScrollView(.horizontal) {
            tiles
        }
        .scrollIndicators(.hidden)
        .animation(.smooth, value: findings)
    }

    private var tiles: some View {
        HStack {
            RulePdfFindingView(systemImage: "doc.on.doc", color: .gray, count: findings.pages, title: Text("Pages", bundle: .module))
            RulePdfFindingView(systemImage: "text.alignleft", color: .teal, count: findings.words, title: Text("Words", bundle: .module))
            RulePdfFindingView(
                systemImage: RuleReviewItem.Kind.table.systemImage, color: RuleReviewItem.Kind.table.color,
                count: findings.tables, title: Text("Tables", bundle: .module)
            )
            RulePdfFindingView(
                systemImage: RuleReviewItem.Kind.character.systemImage, color: RuleReviewItem.Kind.character.color,
                count: findings.characters, title: Text("Characters", bundle: .module)
            )
            RulePdfFindingView(
                systemImage: RuleReviewItem.Kind.rule.systemImage, color: RuleReviewItem.Kind.rule.color,
                count: findings.chapters, title: Text("Chapters", bundle: .module)
            )
        }
    }
}

private struct RulePdfFindingView: View {
    let systemImage: String
    let color: Color
    let count: Int
    let title: Text

    var body: some View {
        if count > 0 {
            VStack {
                Image(systemName: systemImage)
                    .foregroundStyle(color)
                    .symbolEffect(.bounce, value: count)
                Text(count, format: .number)
                    .font(.title3.bold().monospacedDigit())
                    .contentTransition(.numericText(value: Double(count)))
                title
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            .padding()
            .background(color.opacity(0.12), in: .rect(cornerRadius: 12))
            .transition(.scale.combined(with: .opacity))
            .accessibilityElement(children: .combine)
        }
    }
}

/// What was saved, the newest at the bottom, with the icon of its type.
private struct RulePdfMadeItemsView: View {
    let items: [RuleReviewItem]
    let describingId: UUID?

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading) {
                    ForEach(items) { item in
                        RulePdfMadeItemRow(item: item, isDescribing: item.id == describingId)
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
            .onChange(of: describingId) { _, id in
                guard let id else { return }
                withAnimation(.smooth) { proxy.scrollTo(id, anchor: .center) }
            }
        }
    }
}

private struct RulePdfMadeItemRow: View {
    let item: RuleReviewItem
    let isDescribing: Bool

    var body: some View {
        HStack {
            Image(systemName: item.kind.systemImage)
                .foregroundStyle(item.kind.color)
                .accessibilityHidden(true)
            VStack(alignment: .leading) {
                Text(item.name)
                    .lineLimit(1)
                Text(item.kind.singularTitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            if isDescribing {
                ProgressView()
                    .accessibilityLabel(Text("Describing", bundle: .module))
            }
            Text("Page \(item.page)", bundle: .module)
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)
        }
        .padding()
        .background(item.kind.color.opacity(isDescribing ? 0.35 : 0.12), in: .rect(cornerRadius: 12))
        .accessibilityElement(children: .combine)
    }
}

extension RuleReviewItem.Kind {
    /// The name of the group in the review.
    var title: String {
        switch self {
        case .rule: String(localized: "Rules", bundle: .module)
        case .character: String(localized: "Characters", bundle: .module)
        case .table: String(localized: "Tables", bundle: .module)
        }
    }

    /// The name of one item.
    var singularTitle: String {
        switch self {
        case .rule: String(localized: "Rule", bundle: .module)
        case .character: String(localized: "Character", bundle: .module)
        case .table: String(localized: "Table", bundle: .module)
        }
    }

    /// The icon of the module the item belongs to.
    var systemImage: String {
        switch self {
        case .rule: NetworkModules.rule.icon
        case .character: NetworkModules.value.icon
        case .table: NetworkModules.table.icon
        }
    }

    var color: Color {
        switch self {
        case .rule: .brown
        case .character: .orange
        case .table: .blue
        }
    }
}

#endif
