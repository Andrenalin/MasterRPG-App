// @copyright André Trettin

import AdventureRPG
import CoreRPG
import MapRPG
import SwiftUI

/// The Story View of a Solo Game: the step of the story the party is in, its text and the buttons that lead on. It is a view of
/// the game screen's sidebar, next to the Character View, so the player screen stays the one screen of the game.
struct CoMasterStoryView: View {
    let root: GameRoot
    let model: CoMasterGameModel

    /// `nil` in the story's own window, which has no sidebar.
    @Environment(GameScreenModel.self) private var gameScreenModel: GameScreenModel?
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(ScenesManager.self) private var scenesManager

    private var locale: Locale { model.locale }

    var body: some View {
        // Read once from the live map: the phase and the choices are both made of it.
        let situation = root.coMasterController.situation(of: model)
        let phase = CoMasterDirector.phase(of: model.node, in: situation)
        let choices = model.isFinished ? [] : CoMasterDirector.choices(for: model.node, in: situation)
        let room = root.coMasterController.partyRoom(of: model)
        // Those of the step and those of what the party found in the room, each once.
        var seen: Set<UUID> = []
        let found = model.mapIsEntered ? model.partyRoomId.flatMap { model.discoveries[$0] } ?? [] : []
        let tables = (model.node.tables + found.flatMap(\.tables)).filter { seen.insert($0.id).inserted }
        ScrollView {
            VStack(alignment: .leading) {
                if model.isFinished {
                    Text(CoMasterPanelText.endTitle(locale: locale))
                        .font(.headline)
                    Text(CoMasterPanelText.endThanks(locale: locale))
                        .font(.callout)
                    Button {
                        // Not a task of the view: the game screen goes away while the game stops and comes back when it starts.
                        Task { await root.restartCoMaster() }
                    } label: {
                        Text(CoMasterPanelText.restartTitle(locale: locale))
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(model.isWorking)
                } else {
                    Text(model.node.name)
                        .font(.headline)
                    if !model.node.text.isEmpty {
                        Text(model.node.text)
                            .font(.callout)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    // The room the party stands in: what the players would see told, as the story's text does.
                    if let room {
                        Text(room.name)
                            .font(.subheadline.bold())
                        let description = CoMasterPanelText.description(ofRoomContent: root.coMasterController.content(of: room, in: model))
                        if !description.isEmpty {
                            Text(description)
                                .font(.callout)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    // What the party found and heard here: the search, the bodies, the door it listened at, the risk it took.
                    if model.mapIsEntered, let roomId = model.partyRoomId {
                        ForEach(model.discoveries[roomId] ?? []) { discovery in
                            VStack(alignment: .leading) {
                                if let heading = discovery.heading {
                                    Text(heading)
                                        .font(.subheadline.bold())
                                }
                                Text(discovery.text)
                                    .font(.callout)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                    let hasDoors = choices.contains { if case .room = $0 { true } else { false } }
                    if let note = CoMasterPanelText.note(of: phase, hasDoors: hasDoors, locale: locale) {
                        Text(note)
                            .font(.callout)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                if let notice = model.notice {
                    Label {
                        Text(CoMasterPanelText.message(of: notice, locale: locale))
                    } icon: {
                        Image(systemName: "exclamationmark.triangle")
                    }
                    .font(.callout)
                    .foregroundStyle(.orange)
                }
                if !model.isFinished {
                    ForEach(tables) { table in
                        Button {
                            root.coMasterController.showTable(table.id)
#if os(macOS) || os(visionOS)
                            // The generator, which the Table's Generate button opens too: Apple Vision Pro has no game
                            // screen that would show the Table.
                            scenesManager.openWindow(.tableGenerator, selection: WindowItemSelection(itemId: table.id))
#elseif os(iOS)
                            // On a narrow screen the sidebar covers the Table: the story steps aside, the book button brings it back.
                            if horizontalSizeClass == .compact { gameScreenModel?.hideInlineSidebar() }
#endif
                        } label: {
                            Label {
                                Text(CoMasterPanelText.rollTitle(table: table.name, locale: locale))
                            } icon: {
                                Image(systemName: "dice")
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .buttonStyle(.bordered)
                    }
                }
                ForEach(Array(choices.enumerated()), id: \.element.id) { index, choice in
                    // The buttons of one roll stand under what is rolled.
                    if let roll = choice.rollTitle, index == 0 || choices[index - 1].rollTitle != roll {
                        Label {
                            Text(roll)
                        } icon: {
                            Image(systemName: "dice")
                        }
                        .font(.subheadline.bold())
                    }
                    Button {
                        root.coMasterController.perform(choice)
                    } label: {
                        Text(CoMasterPanelText.title(of: choice, locale: locale))
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(model.isWorking)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding()
        }
        .scrollBounceBehavior(.basedOnSize)
    }
}

/// What the game screen does about the story while the Story View may be out of sight.
struct CoMasterStoryEffectsModifier: ViewModifier {
    let root: GameRoot
    let model: CoMasterGameModel?
    let gameScreenModel: GameScreenModel
    @Environment(ScenesManager.self) private var scenesManager

    func body(content: Content) -> some View {
        // One shape with and without a story: a branch would give the content, the table among it, a new identity.
        let phase = model.map { root.coMasterController.phase(of: $0) }
        let isBattleRunning = model != nil && root.battleRoundController.model.isRunning
        content
            // "Start Battle" in the Story View brings up the Battle Round, where the damage is entered: the sidebar
            // panel on the iPhone and iPad, the window on the Mac and Apple Vision Pro.
            .onChange(of: isBattleRunning) { wasRunning, isRunning in
                guard model != nil else { return }
                if isRunning, !wasRunning {
                    showBattleRound()
                } else if wasRunning, !isRunning {
                    showStoryAfterBattle()
                }
            }
            // The battle ends by itself when the last creature of the room falls, whichever view is shown.
            .onChange(of: phase) { _, newPhase in
                if newPhase == .fight(allDown: true) { root.coMasterController.perform(.endBattle) }
            }
            // A tap on the map that the story does not allow says why in the Story View: show it.
            .onChange(of: model?.notice) { _, notice in
                guard notice != nil else { return }
                gameScreenModel.showStoryView()
#if os(visionOS)
                scenesManager.openWindow(.coMasterStory)
#endif
            }
    }

    private func showBattleRound() {
#if os(iOS)
        withAnimation {
            gameScreenModel.setSidebarBattleRound(true)
        }
#else
        scenesManager.openWindow(.battleRound)
#endif
    }

    /// The Battle Round panel closes with the battle: the sidebar shows the story again, where the way on is.
    private func showStoryAfterBattle() {
#if os(iOS)
        withAnimation {
            gameScreenModel.showStoryView()
        }
#elseif os(visionOS)
        scenesManager.openWindow(.coMasterStory)
#endif
    }
}
