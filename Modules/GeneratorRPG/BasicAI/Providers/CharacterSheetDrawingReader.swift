// @copyright André Trettin

#if !os(tvOS)

import CoreGraphics
import Foundation
import PDFKit

/// The boxes and lines a page draws, read from its content stream: the borders of tables, the
/// bars behind their headers, the frames of fields. A page without form fields has no other
/// sign of where a table starts and ends.
enum CharacterSheetDrawingReader {
    struct Shape: Equatable {
        enum Kind { case fill, stroke }
        let rect: CGRect
        let kind: Kind
    }

    /// The distinct drawn boxes and lines of `page` that can be part of a table: not the page's
    /// frame or a background, which would join everything.
    static func cells(of page: PDFPage) -> [CGRect] {
        let size = page.bounds(for: .mediaBox).size
        var seen: Set<[Int]> = []
        var result: [CGRect] = []
        for shape in shapes(of: page) {
            let rect = shape.rect
            guard rect.width < size.width * 0.7, rect.height < size.height * 0.7, rect.width > 0 || rect.height > 0 else { continue }
            guard seen.insert([Int(rect.minX * 2), Int(rect.minY * 2), Int(rect.maxX * 2), Int(rect.maxY * 2)]).inserted else { continue }
            result.append(rect)
        }
        return result
    }

    /// The painted rectangles of `page` in page coordinates; a stroked line is a rectangle without
    /// width or height. Runs over nested forms (`Do`).
    static func shapes(of page: PDFPage) -> [Shape] {
        guard let pageRef = page.pageRef else { return [] }
        let context = Context()
        let table = CGPDFOperatorTableCreate()!
        func set(_ name: String, _ callback: @escaping CGPDFOperatorCallback) {
            CGPDFOperatorTableSetCallback(table, name, callback)
        }
        set("q") { _, info in Context.from(info).push() }
        set("Q") { _, info in Context.from(info).pop() }
        set("cm") { scanner, info in
            var numbers = [CGPDFReal](repeating: 0, count: 6)
            for index in (0..<6).reversed() { CGPDFScannerPopNumber(scanner, &numbers[index]) }
            let matrix = CGAffineTransform(a: numbers[0], b: numbers[1], c: numbers[2], d: numbers[3], tx: numbers[4], ty: numbers[5])
            Context.from(info).concatenate(matrix)
        }
        set("re") { scanner, info in
            var numbers = [CGPDFReal](repeating: 0, count: 4)
            for index in (0..<4).reversed() { CGPDFScannerPopNumber(scanner, &numbers[index]) }
            Context.from(info).addRectangle(CGRect(x: numbers[0], y: numbers[1], width: numbers[2], height: numbers[3]))
        }
        set("m") { scanner, info in
            var y: CGPDFReal = 0, x: CGPDFReal = 0
            CGPDFScannerPopNumber(scanner, &y); CGPDFScannerPopNumber(scanner, &x)
            Context.from(info).move(to: CGPoint(x: x, y: y))
        }
        set("l") { scanner, info in
            var y: CGPDFReal = 0, x: CGPDFReal = 0
            CGPDFScannerPopNumber(scanner, &y); CGPDFScannerPopNumber(scanner, &x)
            Context.from(info).line(to: CGPoint(x: x, y: y))
        }
        // A curve (the rounded corner of a box) counts as the line from where it starts to where it ends.
        set("c") { scanner, info in
            var numbers = [CGPDFReal](repeating: 0, count: 6)
            for index in (0..<6).reversed() { CGPDFScannerPopNumber(scanner, &numbers[index]) }
            Context.from(info).line(to: CGPoint(x: numbers[4], y: numbers[5]))
        }
        for name in ["v", "y"] {
            set(name) { scanner, info in
                var numbers = [CGPDFReal](repeating: 0, count: 4)
                for index in (0..<4).reversed() { CGPDFScannerPopNumber(scanner, &numbers[index]) }
                Context.from(info).line(to: CGPoint(x: numbers[2], y: numbers[3]))
            }
        }
        for name in ["f", "F", "f*"] { set(name) { _, info in Context.from(info).paint(.fill); Context.from(info).endPath() } }
        for name in ["S", "s"] { set(name) { _, info in Context.from(info).paint(.stroke); Context.from(info).endPath() } }
        for name in ["B", "B*", "b", "b*"] { set(name) { _, info in Context.from(info).paint(.fill); Context.from(info).paint(.stroke); Context.from(info).endPath() } }
        set("n") { _, info in Context.from(info).endPath() }
        set("Do") { scanner, info in
            var name: UnsafePointer<CChar>?
            guard CGPDFScannerPopName(scanner, &name), let name else { return }
            Context.from(info).drawForm(named: String(cString: name))
        }

        let stream = CGPDFContentStreamCreateWithPage(pageRef)
        context.table = table
        if let dictionary = pageRef.dictionary {
            var resources: CGPDFDictionaryRef?
            if CGPDFDictionaryGetDictionary(dictionary, "Resources", &resources) { context.pageResources = resources }
        }
        context.run(stream)
        return context.shapes
    }

    final class Context {
        var table: CGPDFOperatorTableRef?
        var pageResources: CGPDFDictionaryRef?
        var shapes: [Shape] = []
        private var matrix = CGAffineTransform.identity
        private var stack: [CGAffineTransform] = []
        private var rectangles: [CGRect] = []
        private var segments: [(CGPoint, CGPoint)] = []
        private var current = CGPoint.zero
        private var streams: [CGPDFContentStreamRef] = []
        private var depth = 0

        static func from(_ info: UnsafeMutableRawPointer?) -> Context {
            Unmanaged<Context>.fromOpaque(info!).takeUnretainedValue()
        }

        func push() { stack.append(matrix) }
        func pop() { if let last = stack.popLast() { matrix = last } }
        func concatenate(_ other: CGAffineTransform) { matrix = other.concatenating(matrix) }
        func addRectangle(_ rect: CGRect) { rectangles.append(rect.applying(matrix)) }
        func move(to point: CGPoint) { current = point.applying(matrix) }
        func line(to point: CGPoint) {
            let next = point.applying(matrix)
            segments.append((current, next))
            current = next
        }
        func paint(_ kind: Shape.Kind) {
            for rect in rectangles { shapes.append(Shape(rect: rect.standardized, kind: kind)) }
            if kind == .stroke {
                for (a, b) in segments {
                    shapes.append(Shape(rect: CGRect(x: min(a.x, b.x), y: min(a.y, b.y), width: abs(a.x - b.x), height: abs(a.y - b.y)), kind: .stroke))
                }
            }
        }
        func endPath() { rectangles = []; segments = [] }

        func drawForm(named name: String) {
            guard depth < 8, let parent = streams.last,
                  let object = CGPDFContentStreamGetResource(parent, "XObject", name),
                  CGPDFObjectGetType(object) == .stream
            else { return }
            var stream: CGPDFStreamRef?
            guard CGPDFObjectGetValue(object, .stream, &stream), let stream else { return }
            guard let dictionary = CGPDFStreamGetDictionary(stream) else { return }
            var resources: CGPDFDictionaryRef?
            if !CGPDFDictionaryGetDictionary(dictionary, "Resources", &resources) { resources = pageResources }
            guard let resources else { return }
            do {
                var subtype: UnsafePointer<CChar>?
                guard CGPDFDictionaryGetName(dictionary, "Subtype", &subtype), let subtype, String(cString: subtype) == "Form" else { return }
                var array: CGPDFArrayRef?
                if CGPDFDictionaryGetArray(dictionary, "Matrix", &array), let array, CGPDFArrayGetCount(array) == 6 {
                    var numbers = [CGPDFReal](repeating: 0, count: 6)
                    for index in 0..<6 { CGPDFArrayGetNumber(array, index, &numbers[index]) }
                    push()
                    concatenate(CGAffineTransform(a: numbers[0], b: numbers[1], c: numbers[2], d: numbers[3], tx: numbers[4], ty: numbers[5]))
                    run(CGPDFContentStreamCreateWithStream(stream, resources, parent))
                    pop()
                    return
                }
            }
            push()
            run(CGPDFContentStreamCreateWithStream(stream, resources, parent))
            pop()
        }

        func run(_ stream: CGPDFContentStreamRef) {
            streams.append(stream)
            depth += 1
            let scanner = CGPDFScannerCreate(stream, table, Unmanaged.passUnretained(self).toOpaque())
            CGPDFScannerScan(scanner)
            CGPDFScannerRelease(scanner)
            depth -= 1
            streams.removeLast()
        }
    }
}

#endif
