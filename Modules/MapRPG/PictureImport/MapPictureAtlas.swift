// @copyright André Trettin

#if !os(tvOS)

import CoreGraphics
import Foundation

/// A picture that can become a map behind a frame of another map.
struct MapAtlasPicture: Identifiable, Equatable, Sendable {
    var id = UUID()
    var name: String
    var pixelWidth: Int
    /// Where it lies on the overview map; `nil` for a gray drawing, which was not looked for.
    var match: MapPictureMatch?
    /// Something is printed over it in its PDF, as on a title page.
    var isPrintedOver = false
}

/// A part of the overview map that has a map already.
struct MapAtlasRegion: Equatable, Sendable {
    var mapId: UUID
    var name: String
    /// In fractions of the overview map.
    var rect: CGRect
    /// Whether the map is known to show exactly this part, so that smaller pictures within it can be placed on it.
    var canHoldMaps = true
}

/// What becomes of one picture.
struct MapAtlasEntry: Identifiable, Equatable, Sendable {
    enum Status: Equatable, Sendable {
        case placed
        /// The same ground as a sharper picture, or as a map that is there already.
        case sameArea(as: String)
        case notFound
        case illustration
    }

    var picture: MapAtlasPicture
    var status: Status
    var isIncluded = false

    var id: UUID { picture.id }

    /// Only a picture with a place on the map can be made into one.
    var canBeIncluded: Bool {
        switch status {
        case .placed, .sameArea: true
        case .notFound, .illustration: false
        }
    }
}

/// Which map a new map's frame is drawn on.
struct MapAtlasStep: Equatable, Sendable {
    enum Parent: Equatable, Sendable {
        case overview
        /// A map that is there already.
        case map(UUID)
        /// A picture made into a map earlier in the same list of steps.
        case picture(UUID)
    }

    var pictureId: UUID
    var parent: Parent
    /// In fractions of the parent's width and height.
    var rect: CGRect
}

/// Sorts pictures of parts of a map into maps within maps. A map lies behind a frame of the smallest map that shows all of
/// it, so there are no levels to name: the ground a map covers says how close it is. Pure.
enum MapPictureAtlas {
    /// Two pictures that share this much of their joint area show the same ground.
    static let sameArea = 0.85
    /// How much of a map has to lie on another one to be behind its frame.
    static let contained = 0.9
    /// How much larger that other one has to be.
    static let larger = 1.3

    /// A file name of this length or shorter is kept as it is.
    static let shortName = 16

    /// What the maps of each book are called, followed by their page: the end of the file name, which is where books of one
    /// series differ ("…KartenwerkOst" gives "Ost"), so that names stay apart where a label cuts them off. Books whose short
    /// names would be the same keep their full names.
    static func shortNames(for fileNames: [String]) -> [String] {
        let shortened = fileNames.map { name in
            guard name.count > shortName else { return name }
            var rest = words(of: name)
            var short = rest.popLast() ?? name
            // A number or two letters ("v2") says too little on its own.
            while short.count < 3 || short.allSatisfy(\.isNumber), let word = rest.popLast() {
                short = word + " " + short
            }
            return short
        }
        let counts = Dictionary(shortened.map { ($0, 1) }, uniquingKeysWith: +)
        return zip(fileNames, shortened).map { full, short in counts[short, default: 0] > 1 ? full : short }
    }

    /// The words of a file name: apart at signs, where small letters turn to capitals, and between letters and numbers.
    private static func words(of name: String) -> [String] {
        var words: [String] = []
        var word = ""
        var previous: Character?
        for character in name {
            let isSign = !character.isLetter && !character.isNumber
            let startsWord = previous.map { previous in
                (previous.isLowercase && character.isUppercase)
                    // "Pack01" parts, "v2" stays whole.
                    || (previous.isLetter && character.isNumber && word.count > 2)
                    || (previous.isNumber && character.isLetter && character.isUppercase)
            } ?? false
            if isSign || startsWord, !word.isEmpty {
                words.append(word)
                word = ""
            }
            if !isSign { word.append(character) }
            previous = character
        }
        if !word.isEmpty { words.append(word) }
        return words
    }

    static func entries(for pictures: [MapAtlasPicture], existing: [MapAtlasRegion]) -> [MapAtlasEntry] {
        var taken = existing.map { (rect: $0.rect, name: $0.name) }
        var statuses: [UUID: MapAtlasEntry.Status] = [:]
        // The sharpest picture of a ground first.
        for picture in pictures.sorted(by: { $0.pixelWidth > $1.pixelWidth }) {
            guard let match = picture.match else {
                statuses[picture.id] = .illustration
                continue
            }
            guard match.isFound else {
                statuses[picture.id] = .notFound
                continue
            }
            if let same = taken.first(where: { overlap($0.rect, match.rect) >= sameArea }) {
                statuses[picture.id] = .sameArea(as: same.name)
            } else {
                statuses[picture.id] = .placed
                taken.append((match.rect, picture.name))
            }
        }
        return pictures.map { picture in
            let status = statuses[picture.id] ?? .notFound
            return MapAtlasEntry(picture: picture, status: status, isIncluded: status == .placed && !picture.isPrintedOver)
        }
    }

    /// The maps to make of the chosen entries, the larger ones first, so that a parent is made before what lies on it.
    static func steps(for entries: [MapAtlasEntry], existing: [MapAtlasRegion]) -> [MapAtlasStep] {
        var parents = existing.filter(\.canHoldMaps).map { (parent: MapAtlasStep.Parent.map($0.mapId), rect: $0.rect) }
        let chosen = entries
            .compactMap { entry -> (id: UUID, rect: CGRect)? in
                guard entry.isIncluded, entry.canBeIncluded, let match = entry.picture.match else { return nil }
                let rect = match.rect.intersection(CGRect(x: 0, y: 0, width: 1, height: 1))
                return rect.isNull ? nil : (entry.id, rect)
            }
            .sorted { area($0.rect) > area($1.rect) }
        return chosen.map { picture in
            let parent = parents
                .filter { area($0.rect) >= area(picture.rect) * larger && share(of: picture.rect, on: $0.rect) >= contained }
                .min { area($0.rect) < area($1.rect) }
            parents.append((.picture(picture.id), picture.rect))
            return MapAtlasStep(
                pictureId: picture.id, parent: parent?.parent ?? .overview,
                rect: parent.map { relative(picture.rect, in: $0.rect) } ?? picture.rect
            )
        }
    }

    /// `rect` in fractions of `outer`, both given in fractions of the same map.
    static func relative(_ rect: CGRect, in outer: CGRect) -> CGRect {
        guard outer.width > 0, outer.height > 0 else { return rect }
        return CGRect(
            x: (rect.minX - outer.minX) / outer.width, y: (rect.minY - outer.minY) / outer.height,
            width: rect.width / outer.width, height: rect.height / outer.height
        )
        .intersection(CGRect(x: 0, y: 0, width: 1, height: 1))
    }

    /// The other way round: a part of `outer` in fractions of the map `outer` is given in.
    static func absolute(_ rect: CGRect, in outer: CGRect) -> CGRect {
        CGRect(
            x: outer.minX + rect.minX * outer.width, y: outer.minY + rect.minY * outer.height,
            width: rect.width * outer.width, height: rect.height * outer.height
        )
    }

    private static func area(_ rect: CGRect) -> Double {
        rect.isNull ? 0 : rect.width * rect.height
    }

    /// The share of `rect` that lies on `other`.
    private static func share(of rect: CGRect, on other: CGRect) -> Double {
        area(rect) > 0 ? area(rect.intersection(other)) / area(rect) : 0
    }

    /// What two rectangles share, of what they cover together.
    private static func overlap(_ first: CGRect, _ second: CGRect) -> Double {
        let shared = area(first.intersection(second))
        let joint = area(first) + area(second) - shared
        return joint > 0 ? shared / joint : 0
    }
}

#endif
