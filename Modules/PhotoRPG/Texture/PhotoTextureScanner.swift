// @copyright André Trettin

import CoreGraphics
import Foundation
import Vision

/// A seamless tile the scan made out of a piece of one photo.
struct PhotoTextureHit: Sendable {
    let material: PhotoTextureMaterial
    /// How sure the classifier was that the piece is `material`, 0...1.
    let confidence: Float
    /// Confidence times how uniform the piece is: what ranks the hits of one photo.
    let score: Float
    /// The tile as a JPEG file, what becomes the Photo.
    let jpeg: Data
    /// The tile small, for the review.
    let preview: CGImage
    let signature: PhotoTextureSignature
}

/// Where the scan looks in a photo.
enum PhotoTextureWindows {
    /// The sides of the windows, as shares of the photo's shorter side: a big one for a wall or a floor that fills the
    /// photo, a small one for a patch of it.
    static let scales: [Double] = [0.5, 0.3]
    /// A window smaller than this, in pixels, has too little detail to make a tile.
    static let minimumSide = 160
    /// The next window starts this share of a window's side further on, so windows overlap.
    static let strideFraction = 0.75

    /// The square windows for a photo of `width` x `height`, the biggest first. They cover the photo to its edges.
    static func rects(width: Int, height: Int) -> [CGRect] {
        guard width > 0, height > 0 else { return [] }
        var rects: [CGRect] = []
        for scale in scales {
            let side = Int(Double(min(width, height)) * scale)
            guard side >= minimumSide else { continue }
            let step = max(Int(Double(side) * strideFraction), 1)
            for y in origins(extent: height, side: side, step: step) {
                for x in origins(extent: width, side: side, step: step) {
                    rects.append(CGRect(x: x, y: y, width: side, height: side))
                }
            }
        }
        return rects
    }

    /// The window starts along one axis: every `step`, and the last one flush with the end.
    static func origins(extent: Int, side: Int, step: Int) -> [Int] {
        guard extent > side else { return [0] }
        var origins = Array(stride(from: 0, through: extent - side, by: step))
        if origins.last != extent - side { origins.append(extent - side) }
        return origins
    }
}

/// Finds pieces of stone, wood and the like in a photo and makes tiles of them.
enum PhotoTextureScanner {
    /// The most tiles one photo gives, the best of each material first.
    static let maximumHitsPerPhoto = 2
    /// The longest side, in pixels, of the window a tile is made from; the tile is 20 % smaller.
    static let maximumWindowSide = 640
    /// The side, in pixels, of the preview of a tile.
    static let previewSide = 192
    /// The side, in pixels, a window is reduced to for the cheap check that it is a uniform surface.
    private static let sampleSide = 64

    /// The tiles of the best pieces of `image` that are one of `materials`. Empty when it has none.
    ///
    /// Each window is first checked for being a uniform surface, which is cheap and rules out most of a scene, and
    /// only then handed to the classifier.
    ///
    /// - Parameter classify: what is on a window; `nil` when it cannot be told. Vision's classifier by default.
    @concurrent
    static func scan(
        _ image: CGImage, materials: Set<PhotoTextureMaterial>,
        classify: @Sendable (CGImage) async -> [PhotoTextureLabel]? = { await labels(of: $0) }
    ) async -> [PhotoTextureHit] {
        guard !materials.isEmpty else { return [] }
        var best: [PhotoTextureMaterial: Candidate] = [:]
        for rect in PhotoTextureWindows.rects(width: image.width, height: image.height) {
            if Task.isCancelled { return [] }
            guard let crop = image.cropping(to: rect),
                  let sample = PhotoTexturePixels(image: crop, width: sampleSide, height: sampleSide) else { continue }
            let homogeneity = PhotoTextureQuality.homogeneity(of: sample)
            guard homogeneity >= PhotoTextureQuality.minimumHomogeneity else { continue }
            guard let labels = await classify(crop),
                  let match = PhotoTextureMatchPolicy.match(labels, materials: materials) else { continue }
            let score = match.confidence * homogeneity
            if score > (best[match.material]?.score ?? 0) {
                best[match.material] = Candidate(crop: crop, material: match.material, confidence: match.confidence, score: score)
            }
        }
        let chosen = best.values.sorted { $0.score > $1.score }.prefix(maximumHitsPerPhoto)
        return chosen.compactMap { hit(for: $0) }
    }

    private struct Candidate {
        let crop: CGImage
        let material: PhotoTextureMaterial
        let confidence: Float
        let score: Float
    }

    static func labels(of image: CGImage) async -> [PhotoTextureLabel]? {
        do {
            let observations = try await ClassifyImageRequest().perform(on: image)
            return observations
                .filter { $0.confidence > 0.05 }
                .map { PhotoTextureLabel(identifier: $0.identifier, confidence: $0.confidence) }
        } catch {
            return nil
        }
    }

    private static func hit(for candidate: Candidate) -> PhotoTextureHit? {
        let side = min(candidate.crop.width, maximumWindowSide)
        let band = Int(Double(side) * PhotoTextureSeamless.bandFraction)
        guard let window = PhotoTexturePixels(image: candidate.crop, width: side, height: side),
              let tile = PhotoTextureSeamless.tile(from: window, band: band),
              let jpeg = tile.jpegData(),
              let tileImage = tile.cgImage(),
              let preview = PhotoTexturePixels(image: tileImage, width: previewSide, height: previewSide)?.cgImage()
        else { return nil }
        return PhotoTextureHit(
            material: candidate.material,
            confidence: candidate.confidence,
            score: candidate.score,
            jpeg: jpeg,
            preview: preview,
            signature: PhotoTextureSignature(tile)
        )
    }
}
