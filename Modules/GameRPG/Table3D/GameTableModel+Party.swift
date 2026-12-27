// @copyright André Trettin

#if os(iOS) || os(macOS) || os(visionOS)
import CoreRPG
import Foundation
import MapRPG
import SwiftUI

/// Keeps the party's standard on a table in step with the viewer's Reduce Motion setting.
struct GameTablePartyMotion: ViewModifier {
    let game: GameTableModel?

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private struct Key: Equatable {
        let hasGame: Bool
        let reduceMotion: Bool
    }

    func body(content: Content) -> some View {
        content.onChange(of: Key(hasGame: game != nil, reduceMotion: reduceMotion), initial: true) { _, key in
            game?.setAnimatesPartyPin(!key.reduceMotion)
        }
    }
}

/// Whose figures a party's standard was drawn for.
struct PartyFiguresKey: Equatable {
    let pinId: UUID
    let heroes: [PartyHero]
}

extension GameTableModel {
    // MARK: - Party Standard

    /// Puts the players in front of the banner of a grouped party, and keeps their photos up to date: one that reaches a
    /// player late is drawn when it arrives.
    func updatePartyFigures(mapModel: MapModel?) {
        guard let pawn = setup.pinPawns.first(where: \.isParty) else {
            partyFiguresTask?.cancel()
            partyFiguresTask = nil
            shownPartyFigures = nil
            return
        }
        pawn.setPartyAnimated(animatesPartyPin)
        let heroes = PartyHero.party(of: mapModel?.mapPins ?? [], includesHidden: renderIsGameMaster)
        let key = PartyFiguresKey(pinId: pawn.pinId, heroes: heroes)
        guard key != shownPartyFigures else { return }
        shownPartyFigures = key
        // Tokens at once, the photos follow.
        pawn.setPartyFigures(heroes: heroes, portraits: [:])
        partyFiguresTask?.cancel()
        let photoIds = heroes.compactMap(\.photoId)
        guard !photoIds.isEmpty else { return }
        partyFiguresTask = Task { [weak self] in
            guard let changes = self?.partyPhotoChanges(photoIds: photoIds) else { return }
            var drawn: [PartyPhotoState]?
            for await states in changes where states != drawn {
                guard !Task.isCancelled, let mapRoot = self?.mapRoot else { return }
                drawn = states
                let portraits = await mapRoot.partyPortraits(of: heroes)
                guard !Task.isCancelled, let self,
                      let pawn = setup.pinPawns.first(where: { $0.pinId == key.pinId && $0.isParty }) else { return }
                pawn.setPartyFigures(heroes: heroes, portraits: portraits)
            }
        }
    }

    /// The viewer's Reduce Motion setting holds the party's standard still.
    func setAnimatesPartyPin(_ isAnimated: Bool) {
        animatesPartyPin = isAnimated
        setup.pinPawns.first(where: \.isParty)?.setPartyAnimated(isAnimated)
    }

    private func partyPhotoChanges(photoIds: [UUID]) -> some AsyncSequence<[PartyPhotoState], Never> {
        Observations { [weak self] in
            guard let self else { return [] }
            return photoIds.map { self.mapRoot.partyPhotoState(photoId: $0) }
        }
    }
}
#endif
