// @copyright André Trettin

#if !os(tvOS)

import Foundation
import GeneratorRPG

/// The name and the texts of a generated map with places: the model's words where it wrote some, the tables' words
/// everywhere else.
struct MapPlaceTexts: Equatable, Sendable {
    var title: String
    var summary: String
    /// By the number of the place.
    var places: [Int: MapPlaceWords]
    /// How many places the model was asked for and did not write.
    var unwritten = 0
    /// What its first failed request said.
    var failure: String?

    /// - Parameter typed: the name the game master typed; it wins over every other.
    func applying(_ written: MapPlaceWriterResult, typed: String) -> MapPlaceTexts {
        var result = self
        if typed.isEmpty, let title = written.title { result.title = title }
        if let summary = written.summary { result.summary = summary }
        for (number, spot) in written.spots {
            result.places[number] = MapPlaceWords(name: spot.name, host: spot.host, people: spot.people, text: spot.text)
        }
        result.unwritten = written.missing.count
        result.failure = written.failure
        return result
    }
}

#endif
