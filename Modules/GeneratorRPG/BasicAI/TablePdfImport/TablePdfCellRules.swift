// @copyright André Trettin

import CoreGraphics
import Foundation

/// Some word processors draw a table cell by cell: each rule is a row of pieces, with a little square where it
/// crosses the rule of a column. This puts the pieces together.
enum TablePdfCellRules {
    /// The thin horizontal shapes of `shapes` as whole rules, or `nil` when the page does not draw its tables in
    /// pieces (so that other pages are read as they are).
    static func joined(_ shapes: [CGRect]) -> [CGRect]? {
        let joints = shapes.filter { $0.width < maximumJointWidth && $0.height < thickness && $0.width > 0 }
        guard joints.count >= minimumJoins else { return nil }
        let pieces = shapes.filter { $0.height < thickness && $0.width >= maximumJointWidth }.sorted { $0.midY > $1.midY }
        var levels: [[CGRect]] = []
        for piece in pieces {
            if let level = levels.last?.first, abs(level.midY - piece.midY) <= tolerance {
                levels[levels.count - 1].append(piece)
            } else {
                levels.append([piece])
            }
        }
        var joins = 0
        var rules: [CGRect] = []
        for (number, level) in levels.enumerated() {
            if number.isMultiple(of: 128), Task.isCancelled { return nil }
            let y = level[0].midY
            let near = joints.filter { abs($0.midY - y) <= tolerance }
            func joint(from: CGFloat, to: CGFloat) -> Bool {
                near.contains { $0.minX <= from + tolerance && $0.maxX >= to - tolerance }
            }
            var current: [CGRect] = []
            for piece in level.sorted(by: { $0.minX < $1.minX }) {
                if let last = current.last, piece.minX <= last.maxX + maximumJointWidth, joint(from: last.maxX, to: piece.minX) {
                    current[current.count - 1] = last.union(piece)
                    joins += 1
                } else if let last = current.last, piece.minX <= last.maxX + tolerance {
                    // Pieces that touch are one rule without a square too (the bottom border of a table).
                    current[current.count - 1] = last.union(piece)
                } else {
                    current.append(piece)
                }
            }
            // The square at the end of a rule belongs to it: every rule of a table then has the same ends.
            rules += current.map { rule in
                let ends = near.filter { abs($0.maxX - rule.minX) <= tolerance || abs($0.minX - rule.maxX) <= tolerance }
                joins += ends.count
                return ends.reduce(rule) { $0.union($1) }
            }
        }
        return joins >= minimumJoins ? rules : nil
    }

    /// A rule of such a table may be this thick (the border of the table).
    static let thickness: CGFloat = 2.5
    private static let maximumJointWidth: CGFloat = 8
    private static let tolerance: CGFloat = 1
    /// A page whose pieces meet this often draws its tables cell by cell.
    private static let minimumJoins = 6
}
