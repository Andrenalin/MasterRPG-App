// @copyright André Trettin

import CoreGraphics
import Foundation
import SwiftUI

/// A player of the party, as a figure in front of the party's banner.
public struct PartyHero: Equatable, Identifiable, Sendable {
    public let id: UUID
    public var color: Color
    public var photoId: UUID?
    public var isDead: Bool
    /// Hidden from the players, which only the game master sees.
    public var isHidden: Bool

    public init(id: UUID, color: Color = .red, photoId: UUID? = nil, isDead: Bool = false, isHidden: Bool = false) {
        self.id = id
        self.color = color
        self.photoId = photoId
        self.isDead = isDead
        self.isHidden = isHidden
    }

    /// The player pins among `pins`, in an order that is the same on every device.
    /// - Parameter includesHidden: whether pins hidden from the players count, which only the game master sees.
    public static func party(of pins: [MapPinModel], includesHidden: Bool) -> [PartyHero] {
        pins
            .filter { $0.isPlayer && (includesHidden || $0.isShown) }
            .sorted { $0.id.uuidString < $1.id.uuidString }
            .map { PartyHero(id: $0.id, color: $0.color, photoId: $0.photoId, isDead: $0.isDead, isHidden: !$0.isShown) }
    }
}

/// Where the parts of the party's standard stand: a round base on the spot, a banner on a pole and the players in front of it.
///
/// All measures are in pin diameters. `x` grows to the right of the spot and `y` upwards from it. The 2D map and the 3D table
/// draw the same parts from these numbers.
public enum PartyStandardLayout {
    /// The area every upright part is drawn into.
    public static let canvas = CGSize(width: 2.4, height: 3.2)
    /// How far the canvas reaches below the spot.
    public static let canvasDepth: CGFloat = 0.6
    /// The height of the canvas's middle above the spot.
    public static let canvasCenterHeight = canvas.height / 2 - canvasDepth
    /// The top of the pole's point above the spot.
    public static let topHeight: CGFloat = 2.6
    /// The height of the crossbar, which the banner hangs and sways from.
    public static let crossbarHeight: CGFloat = 2.2
    public static let bannerWidth: CGFloat = 1.1
    public static let bannerHeight: CGFloat = 1.25
    public static let baseRadius: CGFloat = 1.05
    /// The width and depth of the square the pulsing ring is drawn into.
    public static let ringSize: CGFloat = 2.6
    /// The most figures that stand in front of the banner; a larger party gets a count in place of the rest.
    public static let maximumFigures = 6

    /// One figure: a hero, or the count of those who do not fit.
    public struct Figure: Equatable {
        public enum Content: Equatable {
            case hero(Int)
            case more(Int)
        }

        public let content: Content
        /// The middle of the figure's feet.
        public let feet: CGPoint
        public let size: CGSize
    }

    private static let spacing: CGFloat = 0.62
    private static let frontSize = CGSize(width: 0.75, height: 1.05)
    private static let backSize = CGSize(width: 0.68, height: 0.92)
    private static let frontFeet: CGFloat = -0.3
    private static let backFeet: CGFloat = 0.16

    /// The figures of a party of `count`, the ones behind first. Up to three stand in one row; more stand in two.
    public static func figures(count: Int) -> [Figure] {
        guard count > 0 else { return [] }
        let shown = min(count, maximumFigures)
        let back = shown <= 3 ? 0 : shown / 2
        let front = shown - back
        // Two rows of the same length are moved against each other, so that the back one peeks through.
        let shift = back == front ? spacing / 4 : 0

        func row(_ indices: Range<Int>, shift: CGFloat, feet: CGFloat, size: CGSize) -> [Figure] {
            indices.map { index in
                let place = CGFloat(index - indices.lowerBound) - CGFloat(indices.count - 1) / 2
                let isMore = count > maximumFigures && index == shown - 1
                return Figure(
                    content: isMore ? .more(count - shown + 1) : .hero(index),
                    feet: CGPoint(x: place * spacing + shift, y: feet),
                    size: size
                )
            }
        }

        return row(front ..< shown, shift: -shift, feet: backFeet, size: backSize)
            + row(0 ..< front, shift: shift, feet: frontFeet, size: frontSize)
    }
}
