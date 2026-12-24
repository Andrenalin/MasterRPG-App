// @copyright André Trettin

import CoreRPG
import SwiftUI

/// What the editor knows about the "Generate Room" action of the room being edited: the sheet that asks what kind of room it is
/// (and how large it is, when the map has no scale), the work in progress, and the note that tells how it went.
@MainActor @Observable
final class MapRoomGenerationModel {
    /// The room the sheet is up for; `nil` while no sheet is.
    private(set) var roomId: UUID?
    var kind: MapGeneratorKind = .chamber
    /// The time the room is made like. Choosing another one keeps the kind when that time has it.
    var period: MapPeriod = .fantasy {
        didSet {
            guard !kind.exists(in: period) else { return }
            kind = MapRoomGenerator.selectableKinds(in: period).first ?? .chamber
        }
    }
    private(set) var isBuilding = false
    /// Whether the map has no scale yet: the sheet asks for the length of the room's longest side.
    private(set) var needsScale = false
    /// The length of the room's longest side in meters, for a map without a scale.
    var meters: Double = 5
    private(set) var isWorking = false
    /// How the last generation went, when it is worth saying: the room was too small or too large to be furnished.
    var notice: MapRoomGenerationNotice?
    @ObservationIgnored var task: Task<Void, Never>?

    var isPresented: Bool {
        get { roomId != nil }
        set { if !newValue { cancel() } }
    }

    /// Opens the sheet for a room: its kind is the one its name says, else a general one for the kind of map.
    func begin(roomId: UUID, name: String, isBuilding: Bool, needsScale: Bool, period: MapPeriod = .fantasy) {
        guard !isWorking else { return }
        self.roomId = roomId
        self.needsScale = needsScale
        self.isBuilding = isBuilding
        self.period = period
        kind = MapRoomGenerator.kind(named: name, in: period) ?? (isBuilding ? .livingRoom : .chamber)
    }

    /// The writing model was asked and could not describe the room.
    var writerFailed = false

    func startWork() {
        writerFailed = false
        isWorking = true
    }

    func finish(_ verdict: MapRoomGeneration.Verdict?) {
        isWorking = false
        task = nil
        roomId = nil
        switch verdict {
        case .tooSmall: notice = .tooSmall
        case .tooLarge: notice = .tooLarge
        case .generated: notice = writerFailed ? .notWritten : nil
        case nil: break
        }
    }

    func cancel() {
        task?.cancel()
        task = nil
        isWorking = false
        roomId = nil
    }
}

enum MapRoomGenerationNotice: Identifiable {
    case tooSmall, tooLarge, notWritten

    var id: Self { self }

    var message: LocalizedStringKey {
        switch self {
        case .tooSmall: "The room is too small for furniture. It got its description, ceiling height and textures."
        case .tooLarge: "The room is too large to be furnished. It got its description, ceiling height and textures."
        case .notWritten: "The writing model could not describe the room. It got the generator's own description."
        }
    }
}

/// Hosts the sheet of "Generate Room" and the note about how it went. Empty on screen.
struct MapRoomGenerationHost: View {
    let session: MapEditorSession

    var body: some View {
        @Bindable var model = session.roomGeneration

        Color.clear
            .frame(width: 0, height: 0)
            .allowsHitTesting(false)
            .sheet(isPresented: $model.isPresented) {
                MapRoomGenerationSheetView(session: session)
            }
            .alert(
                Text("Generate Room", bundle: .module),
                isPresented: Binding(get: { model.notice != nil }, set: { if !$0 { model.notice = nil } }),
                presenting: model.notice
            ) { _ in
                Button(String(localized: "OK", bundle: .module)) { model.notice = nil }
            } message: { notice in
                Text(notice.message, bundle: .module)
            }
    }
}

private struct MapRoomGenerationSheetView: View {
    let session: MapEditorSession

    var body: some View {
        @Bindable var model = session.roomGeneration

        NavigationStack {
            Form {
                Section {
                    Picker(selection: $model.period) {
                        ForEach(MapPeriod.allCases) { period in
                            Text(period.title).tag(period)
                        }
                    } label: {
                        Text("Time Period", bundle: .module)
                    }
                    Picker(selection: $model.kind) {
                        ForEach(MapRoomGenerator.selectableKinds(in: model.period), id: \.self) { kind in
                            Text(kind.profile(in: model.period).name).tag(kind)
                        }
                    } label: {
                        Text("Kind of Room", bundle: .module)
                    }
                    if model.needsScale {
                        LabeledContent {
                            TextField(value: $model.meters, format: .number.precision(.fractionLength(0...1))) {
                                Text("Meters", bundle: .module)
                            }
                            .multilineTextAlignment(.trailing)
#if os(iOS) || os(visionOS)
                            .keyboardType(.decimalPad)
#endif
                        } label: {
                            Text("Longest Side of the Room (m)", bundle: .module)
                        }
                    }
                } footer: {
                    Text(
                        model.needsScale
                            ? "This map has no scale yet. The length you give sets it for the whole map. The room gets a new description with an inventory, furniture, a ceiling height, and textures for its floor, walls and doors. What it had before is replaced."
                            : "The room gets a new description with an inventory, furniture, a ceiling height, and textures for its floor, walls and doors. What it had before is replaced.",
                        bundle: .module
                    )
                }
            }
            .formStyle(.grouped)
            // The questions only: Cancel must stay usable while the writing model works.
            .disabled(model.isWorking)
            .navigationTitle(Text("Generate Room", bundle: .module))
#if os(iOS) || os(visionOS)
            .navigationBarTitleDisplayMode(.inline)
#endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(String(localized: "Cancel", bundle: .module)) { model.cancel() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    if model.isWorking {
                        ProgressView()
                    } else {
                        Button(String(localized: "Generate", bundle: .module)) { generate() }
                            .disabled(model.needsScale && !(model.meters > 0))
                    }
                }
            }
        }
    }

    private func generate() {
        let model = session.roomGeneration
        guard let roomId = model.roomId else { return }
        session.route(.generateRoom(roomId: roomId, kind: model.kind, metersAcross: model.needsScale ? model.meters : nil))
    }
}
