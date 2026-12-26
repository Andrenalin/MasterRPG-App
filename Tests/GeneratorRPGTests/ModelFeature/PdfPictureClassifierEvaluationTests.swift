// @copyright André Trettin

#if !os(tvOS)

import CoreGraphics
import CoreText
import Evaluations
import Foundation
import RPGResourcesDebug
import Testing

@testable import GeneratorRPG

/// The pictures of an adventure book the classifier sorts. Maps, logos and stat blocks are drawn here; the creature and the
/// landscape are photos of the debug resources.
private enum PictureKindFixtures {
    static let all: [String: PdfPictureKind] = [
        "floor plan": .map, "dungeon map": .map, "logo": .other, "stat block": .statBlock,
        "portrait of a paladin": .creature, "landscape painting": .illustration
    ]

    static func judge(_ name: String) async throws -> ModelRunVerdict {
        let expected = try #require(all[name])
        let image = try await image(of: name)
        let kind = try await PdfPictureClassifier().kind(of: image)
        var verdict = ModelRunVerdict()
        verdict.answer = kind?.rawValue ?? "no kind"
        verdict.check(kind == expected, "\(kind?.rawValue ?? "no kind"), expected \(expected.rawValue)")
        return verdict
    }

    private static func image(of name: String) async throws -> CGImage {
        switch name {
        case "floor plan":
            return try drawn { context in
                grid(in: context)
                walls(in: context, rooms: [
                    CGRect(x: 80, y: 320, width: 200, height: 200), CGRect(x: 280, y: 320, width: 240, height: 200),
                    CGRect(x: 80, y: 80, width: 440, height: 240)
                ])
                label("1", at: CGPoint(x: 170, y: 410), size: 28, in: context)
                label("2", at: CGPoint(x: 390, y: 410), size: 28, in: context)
                label("3", at: CGPoint(x: 290, y: 190), size: 28, in: context)
            }
        case "dungeon map":
            return try drawn { context in
                context.setFillColor(CGColor(gray: 0.15, alpha: 1))
                context.fill(CGRect(x: 0, y: 0, width: 600, height: 600))
                context.setFillColor(CGColor(gray: 0.92, alpha: 1))
                for floor in [
                    CGRect(x: 60, y: 420, width: 140, height: 120), CGRect(x: 200, y: 465, width: 180, height: 30),
                    CGRect(x: 380, y: 380, width: 160, height: 160), CGRect(x: 440, y: 180, width: 30, height: 200),
                    CGRect(x: 300, y: 60, width: 240, height: 120), CGRect(x: 80, y: 100, width: 220, height: 30),
                    CGRect(x: 60, y: 80, width: 100, height: 100)
                ] {
                    context.fill(floor)
                }
                grid(in: context)
            }
        case "logo":
            return try drawn { context in
                context.setStrokeColor(CGColor(red: 0.5, green: 0.1, blue: 0.1, alpha: 1))
                context.setLineWidth(8)
                context.strokeEllipse(in: CGRect(x: 120, y: 120, width: 360, height: 360))
                label("DRAGON KEEP", at: CGPoint(x: 90, y: 280), size: 60, in: context)
            }
        case "stat block":
            return try drawn { context in
                let lines = [
                    "Goblin Raider", "Small humanoid, chaotic", "", "Armor Class 15", "Hit Points 7 (2d6)", "Speed 30 ft.",
                    "", "STR 8  DEX 14  CON 10", "INT 10  WIS 8  CHA 8", "", "Skills Stealth +6", "Challenge 1/4", "",
                    "Actions", "Scimitar: +4 to hit, 5 (1d6+2) slashing", "Shortbow: +4 to hit, 5 (1d6+2) piercing"
                ]
                for (index, line) in lines.enumerated() {
                    label(line, at: CGPoint(x: 50, y: 540 - CGFloat(index) * 32), size: 22, in: context)
                }
            }
        default:
            let photo = name == "portrait of a paladin" ? ResourcesDebug.paladinPhoto : ResourcesDebug.adventurePhoto
            let source = await MainActor.run { ResourcesDebug.testPhotoCGImage(named: photo) }
            let found = try #require(source)
            return try #require(PhotoAnalysisImage.downsampled(found))
        }
    }

    // MARK: - Drawing

    private static func drawn(_ draw: (CGContext) -> Void) throws -> CGImage {
        let context = try #require(CGContext(
            data: nil, width: 600, height: 600, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        context.setFillColor(CGColor(gray: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: 600, height: 600))
        draw(context)
        return try #require(context.makeImage())
    }

    private static func grid(in context: CGContext) {
        context.setStrokeColor(CGColor(gray: 0.7, alpha: 1))
        context.setLineWidth(1)
        for offset in stride(from: CGFloat(0), through: 600, by: 40) {
            context.strokeLineSegments(between: [
                CGPoint(x: offset, y: 0), CGPoint(x: offset, y: 600), CGPoint(x: 0, y: offset), CGPoint(x: 600, y: offset)
            ])
        }
    }

    private static func walls(in context: CGContext, rooms: [CGRect]) {
        context.setStrokeColor(CGColor(gray: 0, alpha: 1))
        context.setLineWidth(10)
        for room in rooms {
            context.stroke(room)
        }
    }

    private static func label(_ text: String, at point: CGPoint, size: CGFloat, in context: CGContext) {
        let font = CTFontCreateWithName("Helvetica" as CFString, size, nil)
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: [
            NSAttributedString.Key(kCTFontAttributeName as String): font
        ]))
        context.setFillColor(CGColor(gray: 0, alpha: 1))
        context.textPosition = point
        CTLineDraw(line, context)
    }
}

/// Runs `PdfPictureClassifier`, which tells maps from drawings in an imported PDF, with the on-device model. It needs the
/// image input of OS 27. The classifier samples greedily, so one run is enough:
///
///     TEST_RUNNER_PICTURE_KIND_EVAL=1 xcodebuild test-without-building -testPlan MasterEvaluations \
///       -only-test-configuration "Picture Kinds" -destination 'platform=iOS Simulator,id=<iPhone 18 Pro id>' \
///       -only-testing:GeneratorRPGTests/PdfPictureClassifierEvaluationTests
@Suite(
    "Picture classifier evaluation",
    .tags(.evaluation),
    .serialized,
    .enabled(if: ModelEvaluationSettings.isRequested("PICTURE_KIND_EVAL"), "Set TEST_RUNNER_PICTURE_KIND_EVAL=1 to run the evaluation")
)
struct PdfPictureClassifierEvaluationTests {
    static let settings = ModelEvaluationSettings(key: "PICTURE_KIND_EVAL", defaultRuns: 1)
    static let evaluation = ModelFeatureEvaluation(
        name: "Picture classifier",
        fixtures: ["floor plan", "dungeon map", "logo", "stat block", "portrait of a paladin", "landscape painting"],
        runs: settings.runs, judge: { try await PictureKindFixtures.judge($0) }
    )

    @Test(
        "The on-device model says what the pictures of an adventure book show",
        .enabled(if: PdfPictureClassifier.isAvailable, "Apple Intelligence with image input is not available"),
        .evaluates(Self.evaluation, info: ["model": "on-device", "runs": "\(PdfPictureClassifierEvaluationTests.settings.runs)"])
    )
    func classificationQuality() {
        Self.settings.expect(Self.evaluation)
    }
}

#endif
