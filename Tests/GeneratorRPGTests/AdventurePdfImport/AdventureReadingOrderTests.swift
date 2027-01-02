// @copyright André Trettin

import CoreGraphics
import Foundation
import Testing

@testable import GeneratorRPG

@Suite("Adventure PDF reading order")
struct AdventureReadingOrderTests {
    private typealias Item = AdventureReadingOrder.Item

    /// A column of `count` lines, 13 pt apart, from the top `top`.
    private func column(id: Int, x: CGFloat, width: CGFloat = 150, top: CGFloat, count: Int) -> [Item] {
        (0..<count).map { Item(id: id + $0, rect: CGRect(x: x, y: top - CGFloat($0) * 13 - 11, width: width, height: 11)) }
    }

    private func ids(_ parts: [[Item]]) -> [[Int]] {
        parts.map { $0.map(\.id) }
    }

    @Test("Three columns are read one after the other, left to right")
    func columns() {
        // Listed in a scrambled order, as a PDF may store them.
        let items = column(id: 200, x: 400, top: 700, count: 3) + column(id: 0, x: 50, top: 700, count: 3) + column(id: 100, x: 225, top: 700, count: 3)

        let parts = AdventureReadingOrder.parts(of: items, lineHeight: 11)

        #expect(ids(parts) == [[0, 1, 2], [100, 101, 102], [200, 201, 202]])
    }

    @Test("Boxes side by side are read one after the other, though their titles stand in one row")
    func boxes() {
        let titles = [
            Item(id: 0, rect: CGRect(x: 60, y: 700, width: 60, height: 14)),
            Item(id: 100, rect: CGRect(x: 260, y: 700, width: 60, height: 14)),
        ]
        let items = titles + column(id: 1, x: 60, width: 120, top: 660, count: 3) + column(id: 101, x: 260, width: 120, top: 660, count: 3)
        let boxes = [CGRect(x: 50, y: 600, width: 150, height: 130), CGRect(x: 250, y: 600, width: 150, height: 130)]

        let parts = AdventureReadingOrder.parts(of: items, boxes: boxes, lineHeight: 11)

        #expect(parts.flatMap { $0.map(\.id) } == [0, 1, 2, 3, 100, 101, 102, 103])
    }

    @Test("A title band above two columns comes first")
    func titleBand() {
        let band = Item(id: 900, rect: CGRect(x: 50, y: 740, width: 500, height: 40), isPicture: true)
        let items = column(id: 100, x: 400, top: 700, count: 2) + column(id: 0, x: 50, top: 700, count: 2) + [band]

        let parts = AdventureReadingOrder.parts(of: items, lineHeight: 11)

        #expect(ids(parts) == [[900], [0, 1], [100, 101]])
    }

    @Test("A header with a narrow margin and an icon across the gutter does not keep the columns together")
    func headerWithNarrowMargin() {
        let icon = Item(id: 900, rect: CGRect(x: 200, y: 760, width: 100, height: 20), isPicture: true)
        let banner = Item(id: 901, rect: CGRect(x: 50, y: 640, width: 150, height: 120), isPicture: true)
        // The columns start 6 pt below the banner: less than a full line.
        let items = column(id: 100, x: 330, top: 634, count: 3) + column(id: 0, x: 50, top: 634, count: 3) + [banner, icon]

        let parts = AdventureReadingOrder.parts(of: items, lineHeight: 11)
        let flat = ids(parts).flatMap { $0 }

        // The left column is read before the right one.
        #expect(flat.firstIndex(of: 2)! < flat.firstIndex(of: 100)!)
        #expect(flat.firstIndex(of: 0)! > flat.firstIndex(of: 901)!)
    }

    @Test("The lines of one justified column are not cut apart")
    func oneColumnStaysWhole() {
        let items = column(id: 0, x: 50, width: 200, top: 700, count: 20)

        let parts = AdventureReadingOrder.parts(of: items, lineHeight: 11)

        #expect(parts.count == 1)
        #expect(ids(parts)[0] == Array(0..<20))
    }

    @Test("A title in display type that touches the text below is a band: the columns do not interleave")
    func displayTypeBand() {
        // The giant letters of a title are text lines in the PDF, 2 pt above the columns, and a map
        // under the first two columns keeps the gutter between them from reaching down.
        let title = Item(id: 900, rect: CGRect(x: 230, y: 637, width: 290, height: 176))
        let logo = Item(id: 901, rect: CGRect(x: 50, y: 643, width: 150, height: 163), isPicture: true)
        let map = Item(id: 500, rect: CGRect(x: 50, y: 300, width: 318, height: 272), isPicture: true)
        let items = column(id: 200, x: 385, top: 635, count: 14) + column(id: 100, x: 218, top: 635, count: 4)
            + column(id: 0, x: 50, top: 635, count: 4) + [map, title, logo]

        let parts = AdventureReadingOrder.parts(of: items, lineHeight: 11)
        let body = ids(parts).map { $0.filter { $0 != 900 && $0 != 901 } }.filter { !$0.isEmpty }

        #expect(body == [[0, 1, 2, 3], [100, 101, 102, 103], [500], Array(200..<214)])
    }

    @Test("A map under two columns, beside a third that runs past it, does not make the columns interleave")
    func pictureAcrossGutter() {
        let titles = [Item(id: 900, rect: CGRect(x: 230, y: 680, width: 290, height: 20)), Item(id: 901, rect: CGRect(x: 230, y: 640, width: 290, height: 14))]
        let logo = Item(id: 902, rect: CGRect(x: 50, y: 643, width: 150, height: 163), isPicture: true)
        let map = Item(id: 500, rect: CGRect(x: 50, y: 300, width: 318, height: 272), isPicture: true)
        let items = column(id: 200, x: 385, top: 635, count: 14) + column(id: 100, x: 218, top: 635, count: 4)
            + column(id: 0, x: 50, top: 635, count: 4) + [map, logo] + titles

        let parts = AdventureReadingOrder.parts(of: items, lineHeight: 11)
        let flat = ids(parts).flatMap { $0 }
        let columns = flat.filter { $0 < 300 }

        #expect(columns == [0, 1, 2, 3, 100, 101, 102, 103] + Array(200..<214))
        #expect(flat.contains(500) && flat.contains(902))
    }

    @Test("A title line with a large initial comes after the smaller line beside the initial")
    func largeInitial() {
        let above = Item(id: 1, rect: CGRect(x: 286, y: 740, width: 167, height: 48))
        let initialLine = Item(id: 2, rect: CGRect(x: 229, y: 638, width: 289, height: 176))
        let below = Item(id: 3, rect: CGRect(x: 223, y: 610, width: 297, height: 23))

        let parts = AdventureReadingOrder.parts(of: [initialLine, below, above], lineHeight: 11)

        #expect(ids(parts).flatMap { $0 } == [1, 2, 3])
    }

    @Test("A picture between columns stays between them")
    func pictureBetweenColumns() {
        let picture = Item(id: 500, rect: CGRect(x: 225, y: 300, width: 150, height: 400), isPicture: true)
        let items = column(id: 100, x: 400, top: 700, count: 3) + column(id: 0, x: 50, top: 700, count: 3) + [picture]

        let parts = AdventureReadingOrder.parts(of: items, lineHeight: 11)

        #expect(ids(parts) == [[0, 1, 2], [500], [100, 101, 102]])
    }
}
