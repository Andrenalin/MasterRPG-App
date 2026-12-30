// @copyright André Trettin

#if canImport(Testing)
import SwiftUI
import Testing

@testable import DiceRPG

/// CODE_AUDIT_32 §8.3: the dice overlay is as wide as its dice, but never wider than the screen, so they can scroll.
@MainActor
@Suite("Code audit 32 interface: dice")
struct CodeAudit32DiceInterfaceTests {
    private func width(of text: String, offered: CGFloat) throws -> CGFloat {
        let renderer = ImageRenderer(content: IdealWidthWithinOffered { Text(verbatim: text) })
        renderer.proposedSize = ProposedViewSize(width: offered, height: nil)
        renderer.scale = 1
        return CGFloat(try #require(renderer.cgImage).width)
    }

    @Test("What is wider than the offer gets the offered width, what is narrower keeps its own")
    func cappedWidth() throws {
        #expect(try width(of: String(repeating: "dice ", count: 80), offered: 120) <= 120)
        #expect(try width(of: "d6", offered: 120) < 60)
    }
}
#endif
