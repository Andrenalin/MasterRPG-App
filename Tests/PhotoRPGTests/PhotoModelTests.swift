// @copyright André Trettin

#if canImport(Testing)
import CoreRPG
import Foundation
import Testing

@testable import PhotoRPG

@MainActor
struct PhotoModelTests {
    func setUp() async throws -> PhotoModel {
        PhotoModel(id: UUID(), name: "Hello", degrees: 90.0)
    }

    @Test func assignAndDuplicate() async throws {
        let sut = try await setUp()
        let a = sut
        #expect(a == sut)

        let d = sut.duplicate()
        #expect(d.degrees == sut.degrees)

        #expect(d.degrees == a.degrees)
        #expect(d.degrees_.rawValue != sut.degrees_.rawValue)

        // Merge with another replica that was rotated later: the newer value wins from either side.
        let replica = sut.copy()
        replica.degrees = 180.0
        #expect(sut.merge(replica).degrees == 180.0)
        #expect(replica.merge(sut).degrees == 180.0)
        #expect(sut.merge(replica).id == sut.id)
        #expect(sut.degrees == 90.0, "merging leaves the replicas alone")
    }

    @Test func changeValues() async throws {
        let sut = try await setUp()
        let a = sut.copy()
        a.degrees = 180.0
        #expect(a.degrees == 180.0)
        #expect(sut.degrees == 90.0)

        let b = sut.copy()
        var merged = b.merge(a)
        #expect(merged.degrees == 180.0)


        a.degrees = 270.0
        merged = b.merge(a)
        #expect(merged.degrees == 270.0)
    }
    
    @Test func version() async throws  {
        let sut = try await setUp()
        let a = sut.copy()
        #expect(a.version == sut.version)
    }
}
#endif
