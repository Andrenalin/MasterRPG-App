// @copyright André Trettin

#if os(iOS)

import CoreRPG
import DiceRPG
import SnapshotTesting
import SwiftUI
import Testing
import WidgetKit

/// The views of the Home Screen and Lock Screen widgets. The widget sources are compiled into this
/// test bundle (without the `@main` bundle); the widget family is passed in, because it cannot be
/// set outside a widget.
@MainActor
@Suite(.serialized, .snapshots, .tags(.snapshot))
struct DiceRollerWidgetSnapshotTests {
    // snapshot-root: DiceRollerWidget::DiceRollerWidgetView
    @Test("Small dice widget with a roll")
    func smallDiceWidget() {
        assertWidget("Small", size: CGSize(width: 170, height: 170)) {
            DiceRollerWidgetView(entry: entry(rolled: true), previewFamily: .systemSmall)
        }
    }

    @Test("Medium dice widget before the first roll")
    func mediumDiceWidget() {
        assertWidget("Medium", size: CGSize(width: 364, height: 170)) {
            DiceRollerWidgetView(entry: entry(rolled: false), previewFamily: .systemMedium)
        }
    }

    @Test("Large dice widget with a roll")
    func largeDiceWidget() {
        assertWidget("Large", size: CGSize(width: 364, height: 382)) {
            DiceRollerWidgetView(entry: entry(rolled: true), previewFamily: .systemLarge)
        }
    }

    @Test("Large dice widget in dark mode")
    func darkDiceWidget() {
        assertWidget("LargeDark", size: CGSize(width: 364, height: 382), colorScheme: .dark) {
            DiceRollerWidgetView(entry: entry(rolled: true), previewFamily: .systemLarge)
        }
    }

    // snapshot-root: DiceRollerWidget::AccessoryDiceView
    @Test("Lock Screen dice widgets")
    func accessoryDiceWidgets() {
        assertWidget("Accessory", size: CGSize(width: 180, height: 180)) {
            VStack {
                AccessoryDiceView(entry: entry(rolled: true), previewFamily: .accessoryCircular)
                    .frame(width: 72, height: 72)
                AccessoryDiceView(entry: entry(rolled: true), previewFamily: .accessoryRectangular)
                AccessoryDiceView(entry: entry(rolled: true), previewFamily: .accessoryInline)
            }
        }
    }

    // snapshot-root: DiceRollerWidget::ContentWidgetView
    @Test("Small content widget")
    func smallContentWidget() {
        assertWidget("ContentSmall", size: CGSize(width: 170, height: 170)) {
            ContentWidgetView(entry: contentEntry(module: .value, names: ["The Wanderer"]), previewFamily: .systemSmall)
                .padding()
        }
    }

    @Test("Medium content widget with items and without")
    func mediumContentWidgets() {
        assertWidget("ContentMedium", size: CGSize(width: 364, height: 420)) {
            VStack {
                ContentWidgetView(
                    entry: contentEntry(module: .adventure, names: ["Moonlit Keep", "Hidden Passage"]),
                    previewFamily: .systemMedium
                )
                ContentWidgetView(entry: contentEntry(module: .value, names: []), previewFamily: .systemMedium)
            }
            .padding()
        }
    }

    /// A fixed time and fixed ids, so that the pictures do not change from run to run.
    private func entry(rolled: Bool) -> DiceRollerEntry {
        let die = DiceWidgetDice(id: Self.dieId, name: "D20", sides: 20, face: 18)
        let roll = DiceWidgetRoll(
            id: Self.rollId,
            dice: die,
            result: .rolled,
            values: "18",
            sum: 18,
            checked: false,
            timestamp: Self.date
        )
        return DiceRollerEntry(
            date: Self.date,
            snapshot: DiceWidgetSnapshot(selectedDice: die, lastRoll: rolled ? roll : nil)
        )
    }

    private func contentEntry(module: NetworkModules, names: [String]) -> ContentWidgetEntry {
        ContentWidgetEntry(
            date: Self.date,
            snapshot: ContentWidgetSnapshot(
                module: module,
                totalCount: names.count,
                items: names.map { ContentWidgetItem(id: UUID(), name: $0) }
            )
        )
    }

    private static let date = Date(timeIntervalSinceReferenceDate: 800_000_000)
    private static let dieId = UUID(uuidString: "0E0B6A51-6E0C-4B43-8E55-5C7B2E3A9D10") ?? UUID()
    private static let rollId = UUID(uuidString: "5B1F7C2D-9C2B-4F0A-9B7C-2A8D6E4F1B22") ?? UUID()

    private func assertWidget<Content: View>(
        _ name: String,
        size: CGSize,
        colorScheme: ColorScheme = .light,
        testName: String = #function,
        @ViewBuilder content: () -> Content
    ) {
        assertRepositorySnapshot(
            of: content()
                .environment(\.colorScheme, colorScheme)
                .deterministicSnapshotEnvironment()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(colorScheme == .dark ? Color.black : Color.white),
            as: .screen(
                width: size.width,
                height: size.height,
                traits: UITraitCollection(userInterfaceStyle: colorScheme == .dark ? .dark : .light)
            ),
            named: name,
            testName: testName
        )
    }
}

#endif
