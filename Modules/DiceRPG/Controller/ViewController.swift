// @copyright André Trettin

import CoreRPG
import Observation
import SwiftUI

public struct ViewController {
    /// Custom: the standard share only sends the dice reference, which does nothing for dice.
    public let sharingViewType: SharingViewType = .custom
    public let thumbnailRowViewType: ThumbnailRowViewType = .custom
}

extension ViewController: ViewControllable {
    public var hasCustomSpaceAction: Bool { true }

    @MainActor public func sharingView(for itemId: UUID) -> AnyView {
        AnyView(DiceSharingActionView(itemId: itemId).equatable())
    }

    @MainActor public func thumbnailRowView(for itemId: UUID) -> AnyView {
        AnyView(ThumbnailDiceRow(itemId: itemId).equatable())
    }

    @MainActor public func thumbnailRowView(for model: any ItemDataAccessible) -> AnyView {
        AnyView(ThumbnailDiceRow(itemId: model.id, item: model as? DiceModel).equatable())
    }
    
    @MainActor public func rowViewer(source: ItemRowModel, destination: ItemRowModel) -> AnyView {
        AnyView(InlineRowViewer(source: source, destination: destination).equatable())
    }

    // No 4-arg override: `InlineRowViewer` here delegates to `DiceInline`,
    // which resolves via `gameController.gameItem(for:)` (game-session
    // state), not `itemController.itemSync`/`itemOrEmpty` — so it isn't
    // part of the `itemData`-whole-dictionary subscription this override
    // exists to avoid. The 2-arg protocol default already covers this
    // correctly. See CODE_AUDIT_10 §8.1.
}

// MARK: Viewer

public extension ViewController {
    @MainActor func dropChooseView(model: ItemSelectionModel) -> some View {
        DropChooseView(selectionModel: model)
            .environment(model)
    }

    @MainActor func linkListView(type: LinkRootType, itemSelectionModel: ItemSelectionModel) -> some View {
        LinkRootView(type: type, itemSelectionModel: itemSelectionModel)
    }

    @MainActor func viewer(root: DiceRootModel, itemId: UUID, configuration: ViewerConfiguration, dismissAction: (() -> Void)? = nil) -> some View {
        let model = root.itemController.itemOrEmpty(for: itemId)
        return ViewerRootView(model: model, configuration: configuration, dismissAction: dismissAction)
    }
}

public extension ViewController {
    @MainActor func diceRollView(root: DiceRootModel) -> some View {
        DiceFocusRoll()
            .environment(root)
    }

    @MainActor func diceActionBarView(root: DiceRootModel) -> some View {
        DiceFocusActionBar()
            .environment(root)
    }

    /// The button that rolls the focused dice, on its own: the 3D table's dice popover puts it
    /// in front of the result.
    @MainActor func diceRollButtonView(root: DiceRootModel) -> some View {
        DiceFocusRollButton()
            .environment(root)
    }

    /// The dice bag of the 3D table's dice edit mode: the kinds in `supportedSides` with their
    /// count in the focused set out of `poolSize`, tapping adds one to the set; with the buttons
    /// that close the mode and that roll.
    @MainActor func diceTableBagView(root: DiceRootModel, supportedSides: Set<Int>, poolSize: Int) -> some View {
        DiceTableBag(supportedSides: supportedSides, poolSize: poolSize)
            .environment(root)
    }

    /// The button that enters the 3D table's dice edit mode (`DiceDisplayModel.isEditing`).
    @MainActor func diceTableEditButtonView(root: DiceRootModel) -> some View {
        DiceTableEditButton()
            .environment(root)
    }

    /// The button over one die of the focused set, at `setIndex`, in the table's dice edit mode:
    /// removes the die.
    @MainActor func diceTableRemoveButtonView(root: DiceRootModel, setIndex: Int) -> some View {
        DiceTableRemoveButton(setIndex: setIndex)
            .environment(root)
    }

    @MainActor func diceResultView(root: DiceRootModel) -> some View {
        DiceFocusResult()
            .environment(root)
    }

    @MainActor func dicePlayerView(root: DiceRootModel) -> some View {
        DicePlayerRoot()
            .environment(root)
    }

    @MainActor func overlayGameView(root: DiceRootModel) -> some View {
        RootDiceOverlay()
            .environment(root)
    }

    /// A quick dice slot's dice: tapping focuses and rolls them, and shares the result.
    @MainActor func quickDiceRollButton(root: DiceRootModel, diceId: UUID, resultCategory: ResultCategory?) -> some View {
        QuickDiceRollButton(diceId: diceId, resultCategory: resultCategory)
            .environment(root)
    }

    /// The value of a quick dice slot's dice, opening the compare-value editor on tap. Empty for
    /// dice that neither compare nor scale their count by a value.
    @MainActor func quickDiceValueButton(root: DiceRootModel, diceId: UUID, onValueChange: @escaping (Int) -> Void) -> some View {
        QuickDiceValueButton(diceId: diceId, onValueChange: onValueChange)
            .environment(root)
    }

    /// The dice list for choosing a quick dice slot's base dice into `selectionModel`.
    @MainActor func quickDicePickerView(root: DiceRootModel, selectionModel: ItemSelectionModel) -> some View {
        QuickDicePicker(selectionModel: selectionModel)
            .environment(root)
    }

    /// The dice overlay's entry for another player: name, supporter crown and the result of
    /// the dice they last shared. `diceId` comes from `DiceGameStorable.playerDiceId(named:)`.
    @MainActor func dicePlayerResultView(root: DiceRootModel, diceId: UUID) -> some View {
        DicePlayerLabel(playerId: diceId, isEditing: false)
            .environment(root)
    }
}

// MARK: - Dice

public extension ViewController {
    @MainActor
    func viewDice(root: DiceRootModel, with id: UUID?, for resultCategory: ResultCategory, player: Bool) -> some View {
        DiceInline(itemId: id ?? UUID(), resultCategory: resultCategory, player: player)
    }
}

extension ViewController {
    /// Base row height with no extra result rows — matches `DieViewerView`'s
    /// 44pt die circle plus its padding/shadow chrome. See CODE_AUDIT §8.3.
    private static let baseGameDiceHeight: CGFloat = 82.0
    /// Extra height contributed by each additional stacked result row.
    private static let perResultRowHeight: CGFloat = 36.0
    /// - Parameter scale: the Dynamic Type factor of `DieViewerView`'s die, so the row grows
    ///   with it. See CODE_AUDIT_31 §8.4.
    @MainActor
    func height(for dice: DiceModel, scale: CGFloat = 1, minResult: Int = 0, maxResult: Int = 25) -> CGFloat {
        var values = dice.dice.reduce(0) { $1.result.count > $0 ? $1.result.count : $0 } - 1
        values = min(max(minResult, values), maxResult)
        return (CGFloat(values) * Self.perResultRowHeight + Self.baseGameDiceHeight) * scale
    }
}
