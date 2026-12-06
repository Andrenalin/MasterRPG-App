// @copyright André Trettin

#if !os(tvOS)

import CoreGraphics
import Foundation

/// The small boxes a sheet draws for its values (a number with its half and fifth in a box
/// split into three), found from the drawn lines: the lines that touch form one box, and only a
/// box of the size of a value box counts. Tables and page frames are far larger.
enum CharacterSheetValueBoxes {
    static let width: ClosedRange<CGFloat> = 12...70
    static let height: ClosedRange<CGFloat> = 8...40

    static func boxes(from cells: [CGRect]) -> [CGRect] {
        guard !cells.isEmpty, cells.count <= 4000 else { return [] }
        let inflated = cells.map { $0.insetBy(dx: -1, dy: -1) }
        var parent = Array(0..<cells.count)
        func root(_ index: Int) -> Int {
            var index = index
            while parent[index] != index {
                parent[index] = parent[parent[index]]
                index = parent[index]
            }
            return index
        }
        for a in 0..<cells.count {
            for b in (a + 1)..<cells.count where inflated[a].intersects(inflated[b]) {
                parent[root(a)] = root(b)
            }
        }
        var union: [Int: CGRect] = [:]
        for index in cells.indices {
            let key = root(index)
            union[key] = union[key].map { $0.union(cells[index]) } ?? cells[index]
        }
        return union.values.filter { width.contains($0.width) && height.contains($0.height) }
            .sorted { ($0.minY, $0.minX) < ($1.minY, $1.minX) }
    }
}

#endif
