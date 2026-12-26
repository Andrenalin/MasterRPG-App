// @copyright André Trettin

import CoreRPG
import Foundation
import Testing

/// Devices compare these numbers over the network and keep content by them. A change of the encoding changes every version
/// between two builds of the app, so each kind has a value written down here: change it only on purpose.
@Suite("Golden version values")
struct GoldenVersionTests {
    private struct Sample: Encodable {
        let b = "second"
        let a = 1
        let c = [1.5, 2.25]
    }

    @Test("The digest of a value is the same in every build")
    func digest() {
        #expect(StableVersionDigest.digest(Sample()) == -1_458_448_991_115_029_608)
    }

    @Test("The digest of an item's synced properties is the same in every build")
    @MainActor
    func metadataDigest() {
        #expect(NetworkPackageVersion.metadataDigest(name: "Name", description: "Text", entries: [ChildEntryModel](), degrees: 90) == -4_118_840_864_025_457_794)
    }
}
