// @copyright André Trettin

import CoreRPG
import SwiftUI

/// The last roll of a character value entry's dice: the result, with the battle round it was made
/// in while a battle ran ("Surprise" for round 0).
struct EntryRollLabel: View {
    let record: EntryRollRecord
    let icon: String

    var body: some View {
        Label {
            // Snaps to the new roll instead of cross-fading two texts of different length.
            Group {
                switch record.round {
                case .none:
                    Text(verbatim: record.resultText)
                case 0:
                    Text("Surprise: \(record.resultText)", bundle: .module)
                case let round?:
                    Text("R\(round): \(record.resultText)", bundle: .module)
                }
            }
            .contentTransition(.identity)
        } icon: {
            Image(systemName: icon)
        }
    }
}

#Preview {
    VStack(alignment: .leading) {
        EntryRollLabel(record: EntryRollRecord(round: nil, resultText: "17"), icon: "dice")
        EntryRollLabel(record: EntryRollRecord(round: 0, resultText: "17"), icon: "dice")
        EntryRollLabel(record: EntryRollRecord(round: 3, resultText: "17"), icon: "dice")
    }
}
