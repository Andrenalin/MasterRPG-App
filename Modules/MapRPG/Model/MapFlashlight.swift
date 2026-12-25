// @copyright André Trettin

import CoreGraphics
import Foundation

/// The flashlight mode of a map: whether it is on, and the ground the players' lights have passed over. That ground stays
/// dimly seen after they move on. It is a coarse grid over the canvas with one bit per cell, so it stays small enough to
/// travel with the map.
public struct MapFlashlight: Codable, Equatable, Hashable, Sendable {
    public var isOn: Bool
    public private(set) var columns: Int
    public private(set) var rows: Int
    /// One bit per cell, row by row; empty while nothing has been seen.
    public private(set) var explored: Data

    static let cellsOnLongSide = 192

    public init(isOn: Bool = false) {
        self.isOn = isOn
        columns = 0
        rows = 0
        explored = Data()
    }

    /// The grid a canvas of this size is cut into.
    static func grid(for canvas: CGSize) -> (columns: Int, rows: Int) {
        let longer = max(canvas.width, canvas.height)
        guard longer > 0, canvas.width > 0, canvas.height > 0, longer.isFinite else { return (0, 0) }
        let cell = longer / CGFloat(cellsOnLongSide)
        return (max(1, Int((canvas.width / cell).rounded(.up))), max(1, Int((canvas.height / cell).rounded(.up))))
    }

    /// Whether the memory belongs to a canvas of this size; after the picture was replaced by one of another shape it does not.
    func fits(_ canvas: CGSize) -> Bool {
        let grid = Self.grid(for: canvas)
        return grid.columns == columns && grid.rows == rows && explored.count == (columns * rows + 7) / 8
    }

    func isExplored(column: Int, row: Int) -> Bool {
        guard column >= 0, column < columns, row >= 0, row < rows else { return false }
        let index = row * columns + column
        guard index / 8 < explored.count else { return false }
        return explored[explored.startIndex + index / 8] & (1 << (index % 8)) != 0
    }

    public func isExplored(_ point: CGPoint, canvas: CGSize) -> Bool {
        guard fits(canvas) else { return false }
        return isExplored(column: Int(point.x / canvas.width * CGFloat(columns)), row: Int(point.y / canvas.height * CGFloat(rows)))
    }

    /// Remembers every cell whose middle lies inside `outline`, and, with `sight`, inside one of those outlines too.
    mutating func explore(_ outline: [CGPoint], canvas: CGSize, sight: [[CGPoint]]? = nil) {
        let grid = Self.grid(for: canvas)
        guard grid.columns > 0, grid.rows > 0, outline.count >= 3 else { return }
        if !fits(canvas) {
            columns = grid.columns
            rows = grid.rows
            explored = Data(count: (columns * rows + 7) / 8)
        }
        let cellWidth = canvas.width / CGFloat(columns)
        let cellHeight = canvas.height / CGFloat(rows)
        let xs = outline.map(\.x)
        let ys = outline.map(\.y)
        let firstRow = max(0, Int(ys.min()! / cellHeight))
        let lastRow = min(rows - 1, Int(ys.max()! / cellHeight))
        let firstColumn = max(0, Int(xs.min()! / cellWidth))
        let lastColumn = min(columns - 1, Int(xs.max()! / cellWidth))
        guard firstRow <= lastRow, firstColumn <= lastColumn else { return }
        // Written back once: every single bit set on the property would copy the whole grid.
        var bytes = [UInt8](explored)
        for row in firstRow...lastRow {
            for column in firstColumn...lastColumn {
                let index = row * columns + column
                guard bytes[index / 8] & (1 << (index % 8)) == 0 else { continue }
                let middle = CGPoint(x: (CGFloat(column) + 0.5) * cellWidth, y: (CGFloat(row) + 0.5) * cellHeight)
                guard MapLighting.contains(outline, middle),
                      sight?.contains(where: { MapLighting.contains($0, middle) }) != false else { continue }
                bytes[index / 8] |= 1 << (index % 8)
            }
        }
        explored = Data(bytes)
    }

    /// What two devices remember together.
    func merged(with other: MapFlashlight) -> MapFlashlight {
        var result = other
        guard other.columns == columns, other.rows == rows, other.explored.count == explored.count else {
            if other.explored.isEmpty {
                result.columns = columns
                result.rows = rows
                result.explored = explored
            }
            return result
        }
        result.explored = Data(zip(explored, other.explored).map { $0 | $1 })
        return result
    }

    /// The form the database keeps.
    var storedData: Data? {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        return try? encoder.encode(self)
    }

    init?(storedData: Data?) {
        guard let storedData, !storedData.isEmpty, let value = try? JSONDecoder().decode(MapFlashlight.self, from: storedData) else {
            return nil
        }
        self = value
    }
}
