// @copyright André Trettin

#if !os(tvOS)

import Foundation
import GeneratorRPG
import MapRPG
import Testing

@testable import AdventureRPG

@Suite("Adventure generator time periods")
struct AdventureGeneratorPeriodTests {
    @Test("The outline is asked for places of the period and told when it plays", arguments: MapPeriod.allCases)
    func outlineRequest(period: MapPeriod) {
        var settings = AdventureGeneratorSettings()
        settings.period = period
        let request = settings.outlineRequest(language: "English")
        #expect(request.places == MapPlaces.choices(in: period))
        #expect(!request.places.isEmpty)
        #expect(request.places.contains { $0.name == request.startPlace }, "the start is one of the allowed places")
        #expect(request.tone.contains("present day") == (period == .modern))
        #expect(request.tone.contains("science fiction") == (period == .future))
    }

    @Test("Changing the period moves the start to a place of that period, and keeps the model's choice")
    func start() {
        var settings = AdventureGeneratorSettings()
        #expect(settings.start == .tavern)
        settings.period = .modern
        #expect(settings.start == .bar)
        settings.start = .automatic
        settings.period = .future
        #expect(settings.start == .automatic)
    }

    @Test("Every start is a place the map generator builds", arguments: MapPeriod.allCases)
    func startsAreBuildable(period: MapPeriod) {
        let names = Set(MapPlaces.choices(in: period).map(\.name))
        for start in AdventureGeneratorStart.choices(in: period) where start != .automatic {
            #expect(names.contains(start.placeName), "\(start) is no place of \(period)")
        }
    }
}

#endif
