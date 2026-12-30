// @copyright André Trettin

import CoreRPG
import SwiftUI

// The drawn parts of the party's standard. The 2D map stacks them as they are, the 3D table renders each to a texture of its
// own, so that both show the same design. Every part is measured in `unit`, the points of one pin diameter.

private enum PartyStandardColor {
    static let gold = LinearGradient(
        colors: [Color(red: 1, green: 0.9, blue: 0.55), Color(red: 0.86, green: 0.66, blue: 0.22), Color(red: 0.62, green: 0.43, blue: 0.1)],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )
    static let goldEdge = Color(red: 0.36, green: 0.24, blue: 0.05)
    static let wood = LinearGradient(
        colors: [Color(red: 0.36, green: 0.22, blue: 0.1), Color(red: 0.62, green: 0.43, blue: 0.23), Color(red: 0.28, green: 0.16, blue: 0.07)],
        startPoint: .leading,
        endPoint: .trailing
    )
    static let crimson = Color(red: 0.66, green: 0.07, blue: 0.11)
    static let crimsonDark = Color(red: 0.38, green: 0.02, blue: 0.07)
    static let crimsonLight = Color(red: 0.82, green: 0.16, blue: 0.17)
}

/// The round stone base with a golden rim, seen from above. A square of twice the base's radius.
public struct PartyBaseArt: View {
    let unit: CGFloat

    public init(unit: CGFloat) {
        self.unit = unit
    }

    public var body: some View {
        ZStack {
            Circle()
                .fill(RadialGradient(
                    colors: [Color(white: 0.55), Color(white: 0.34), Color(white: 0.2)],
                    center: .center,
                    startRadius: 0,
                    endRadius: unit * PartyStandardLayout.baseRadius
                ))
            Circle()
                .strokeBorder(PartyStandardColor.gold, lineWidth: unit * 0.13)
            Circle()
                .strokeBorder(PartyStandardColor.goldEdge, lineWidth: unit * 0.015)
            Circle()
                .stroke(.black.opacity(0.45), lineWidth: unit * 0.04)
                .padding(unit * 0.17)
            ForEach(0 ..< 12, id: \.self) { index in
                Circle()
                    .fill(PartyStandardColor.gold)
                    .frame(width: unit * 0.08)
                    .offset(y: -unit * (PartyStandardLayout.baseRadius - 0.26))
                    .rotationEffect(.degrees(Double(index) * 30))
            }
        }
        .frame(width: unit * PartyStandardLayout.baseRadius * 2, height: unit * PartyStandardLayout.baseRadius * 2)
    }
}

/// The glowing ring around the base, which pulses. A square of `PartyStandardLayout.ringSize`.
public struct PartyRingArt: View {
    let unit: CGFloat

    public init(unit: CGFloat) {
        self.unit = unit
    }

    public var body: some View {
        Circle()
            .stroke(Color(red: 1, green: 0.84, blue: 0.35).opacity(0.85), lineWidth: unit * 0.05)
            .shadow(color: .yellow, radius: unit * 0.07)
            .padding(unit * 0.14)
            .frame(width: unit * PartyStandardLayout.ringSize, height: unit * PartyStandardLayout.ringSize)
    }
}

/// The canvas the upright parts share, with a part placed by its middle: `x` right of the spot and `y` above it.
private struct PartyCanvas<Content: View>: View {
    let unit: CGFloat
    @ViewBuilder let content: Content

    var body: some View {
        ZStack {
            Color.clear
            content
        }
        .frame(width: unit * PartyStandardLayout.canvas.width, height: unit * PartyStandardLayout.canvas.height)
    }
}

private extension View {
    /// Moves a view of a canvas so that its middle is at `x`, `y` from the spot.
    func partyPlace(x: CGFloat = 0, y: CGFloat, unit: CGFloat) -> some View {
        offset(x: x * unit, y: (PartyStandardLayout.canvasCenterHeight - y) * unit)
    }
}

/// The wooden pole with its golden point and the crossbar the banner hangs from.
public struct PartyPoleArt: View {
    let unit: CGFloat

    public init(unit: CGFloat) {
        self.unit = unit
    }

    public var body: some View {
        PartyCanvas(unit: unit) {
            Capsule()
                .fill(PartyStandardColor.wood)
                .stroke(.black.opacity(0.7), lineWidth: unit * 0.015)
                .frame(width: unit * 0.11, height: unit * 2.34)
                .partyPlace(y: 1.17, unit: unit)
            // The crossbar with a knob at each end.
            Capsule()
                .fill(PartyStandardColor.gold)
                .stroke(PartyStandardColor.goldEdge, lineWidth: unit * 0.012)
                .frame(width: unit * 1.34, height: unit * 0.09)
                .partyPlace(y: PartyStandardLayout.crossbarHeight, unit: unit)
            ForEach([-1.0, 1.0], id: \.self) { side in
                Circle()
                    .fill(PartyStandardColor.gold)
                    .stroke(PartyStandardColor.goldEdge, lineWidth: unit * 0.012)
                    .frame(width: unit * 0.15)
                    .partyPlace(x: side * 0.68, y: PartyStandardLayout.crossbarHeight, unit: unit)
                // A tassel.
                Capsule()
                    .fill(PartyStandardColor.gold)
                    .stroke(PartyStandardColor.goldEdge, lineWidth: unit * 0.01)
                    .frame(width: unit * 0.07, height: unit * 0.26)
                    .partyPlace(x: side * 0.68, y: PartyStandardLayout.crossbarHeight - 0.19, unit: unit)
            }
            PartyFinialShape()
                .fill(PartyStandardColor.gold)
                .stroke(PartyStandardColor.goldEdge, lineWidth: unit * 0.015)
                .frame(width: unit * 0.24, height: unit * 0.32)
                .partyPlace(y: PartyStandardLayout.topHeight - 0.16, unit: unit)
        }
    }
}

/// The swallow-tailed cloth with its golden border and emblem.
public struct PartyBannerArt: View {
    let unit: CGFloat

    public init(unit: CGFloat) {
        self.unit = unit
    }

    public var body: some View {
        PartyCanvas(unit: unit) {
            ZStack {
                PartyBannerShape()
                    .fill(LinearGradient(
                        stops: [
                            .init(color: PartyStandardColor.crimsonDark, location: 0),
                            .init(color: PartyStandardColor.crimsonLight, location: 0.26),
                            .init(color: PartyStandardColor.crimson, location: 0.5),
                            .init(color: PartyStandardColor.crimsonDark, location: 0.68),
                            .init(color: PartyStandardColor.crimsonLight, location: 0.85),
                            .init(color: PartyStandardColor.crimson, location: 1),
                        ],
                        startPoint: .leading,
                        endPoint: .trailing
                    ))
                PartyBannerShape()
                    .stroke(PartyStandardColor.gold, lineWidth: unit * 0.075)
                PartyBannerShape()
                    .stroke(PartyStandardColor.gold, lineWidth: unit * 0.018)
                    .padding(unit * 0.1)
                Image(systemName: "shield.fill")
                    .resizable()
                    .scaledToFit()
                    .foregroundStyle(PartyStandardColor.gold)
                    .frame(width: unit * 0.54, height: unit * 0.62)
                    .shadow(color: .black.opacity(0.6), radius: unit * 0.02, y: unit * 0.02)
                    .overlay {
                        Image(systemName: "star.fill")
                            .resizable()
                            .scaledToFit()
                            .foregroundStyle(PartyStandardColor.crimson)
                            .frame(width: unit * 0.28, height: unit * 0.28)
                            .offset(y: -unit * 0.04)
                    }
                    .offset(y: -unit * 0.1)
            }
            .frame(width: unit * PartyStandardLayout.bannerWidth, height: unit * PartyStandardLayout.bannerHeight)
            .partyPlace(y: PartyStandardLayout.crossbarHeight - PartyStandardLayout.bannerHeight / 2, unit: unit)
        }
    }
}

/// The players standing in front of the banner.
public struct PartyFiguresArt: View {
    let unit: CGFloat
    let heroes: [PartyHero]
    let portraits: [UUID: PartyPortrait]

    public init(unit: CGFloat, heroes: [PartyHero], portraits: [UUID: PartyPortrait]) {
        self.unit = unit
        self.heroes = heroes
        self.portraits = portraits
    }

    public var body: some View {
        PartyCanvas(unit: unit) {
            ForEach(Array(PartyStandardLayout.figures(count: heroes.count).enumerated()), id: \.offset) { _, figure in
                PartyFigureArt(unit: unit, figure: figure, heroes: heroes, portraits: portraits)
                    .frame(width: figure.size.width * unit, height: figure.size.height * unit)
                    .partyPlace(x: figure.feet.x, y: figure.feet.y + figure.size.height / 2, unit: unit)
            }
        }
    }
}

private struct PartyFigureArt: View {
    let unit: CGFloat
    let figure: PartyStandardLayout.Figure
    let heroes: [PartyHero]
    let portraits: [UUID: PartyPortrait]

    var body: some View {
        switch figure.content {
        case .hero(let index):
            PartyHeroArt(unit: unit, hero: heroes[index], portrait: heroes[index].photoId.flatMap { portraits[$0] })
        case .more(let count):
            Circle()
                .fill(PartyStandardColor.gold)
                .stroke(PartyStandardColor.goldEdge, lineWidth: unit * 0.03)
                .overlay {
                    PartyCountArt(text: "+" + count.formatted(), height: unit * 0.31)
                }
                .padding(unit * 0.06)
                .frame(maxHeight: .infinity, alignment: .bottom)
        }
    }
}

/// A number that is part of the picture: it is drawn as high as the picture needs, not as large as the reader's text. A
/// canvas scales it in one pass, so `ImageRenderer` draws the same for the 3D table.
private struct PartyCountArt: View {
    let text: String
    let height: CGFloat

    var body: some View {
        Canvas { context, size in
            let resolved = context.resolve(
                Text(verbatim: text).font(.system(.largeTitle, design: .rounded, weight: .heavy)).foregroundStyle(.black)
            )
            let natural = resolved.measure(in: CGSize(width: .max, height: .max))
            guard natural.height > 0 else { return }
            context.translateBy(x: size.width / 2, y: size.height / 2)
            context.scaleBy(x: height / natural.height, y: height / natural.height)
            context.draw(resolved, at: .zero, anchor: .center)
        }
        .accessibilityLabel(Text(verbatim: text))
    }
}

/// One player: the photo's subject, else the photo in a medallion, else a token in the pin's color.
private struct PartyHeroArt: View {
    let unit: CGFloat
    let hero: PartyHero
    let portrait: PartyPortrait?

    var body: some View {
        ZStack(alignment: .bottom) {
            Ellipse()
                .fill(.black.opacity(0.45))
                .frame(width: unit * 0.66, height: unit * 0.24)
                .blur(radius: unit * 0.03)
            Ellipse()
                .fill(hero.color.gradient)
                .stroke(.white, lineWidth: unit * 0.025)
                .frame(width: unit * 0.56, height: unit * 0.19)
                .padding(.bottom, unit * 0.025)
            Group {
                if let portrait, portrait.isCutout {
                    Image(decorative: portrait.image, scale: 1)
                        .resizable()
                        .scaledToFit()
                        .shadow(color: .black.opacity(0.8), radius: unit * 0.025)
                } else if let portrait {
                    PartyMedallionArt(unit: unit, image: portrait.image, color: hero.color)
                } else {
                    PartyTokenArt(unit: unit, color: hero.color)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
            .padding(.bottom, unit * 0.1)
            .grayscale(hero.isDead ? 1 : 0)
            if hero.isDead {
                Image(systemName: "xmark")
                    .resizable()
                    .scaledToFit()
                    .foregroundStyle(.white)
                    .shadow(color: .black, radius: unit * 0.03)
                    .padding(unit * 0.16)
                    .frame(maxHeight: .infinity)
            }
        }
        .opacity(hero.isHidden ? 0.5 : 1)
    }
}

private struct PartyMedallionArt: View {
    let unit: CGFloat
    let image: CGImage
    let color: Color

    var body: some View {
        VStack(spacing: -unit * 0.02) {
            Image(decorative: image, scale: 1)
                .resizable()
                .scaledToFill()
                .frame(width: unit * 0.64, height: unit * 0.64, alignment: .top)
                .clipShape(.circle)
                .overlay {
                    Circle().strokeBorder(PartyStandardColor.gold, lineWidth: unit * 0.065)
                }
            Capsule()
                .fill(PartyStandardColor.gold)
                .frame(width: unit * 0.09, height: unit * 0.16)
        }
    }
}

/// A playing piece: a head on rounded shoulders.
private struct PartyTokenArt: View {
    let unit: CGFloat
    let color: Color

    var body: some View {
        VStack(spacing: -unit * 0.05) {
            Circle()
                .fill(color.gradient)
                .stroke(.white, lineWidth: unit * 0.03)
                .frame(width: unit * 0.3, height: unit * 0.3)
                .zIndex(1)
            UnevenRoundedRectangle(
                topLeadingRadius: unit * 0.24,
                bottomLeadingRadius: unit * 0.07,
                bottomTrailingRadius: unit * 0.07,
                topTrailingRadius: unit * 0.24
            )
            .fill(color.gradient)
            .stroke(.white, lineWidth: unit * 0.03)
            .frame(width: unit * 0.48, height: unit * 0.46)
        }
    }
}

private struct PartyBannerShape: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.midX, y: rect.maxY - rect.height * 0.18))
        path.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
        path.closeSubpath()
        return path
    }
}

private struct PartyFinialShape: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.midX, y: rect.minY))
        path.addQuadCurve(to: CGPoint(x: rect.midX, y: rect.maxY), control: CGPoint(x: rect.maxX + rect.width * 0.45, y: rect.maxY * 0.7))
        path.addQuadCurve(to: CGPoint(x: rect.midX, y: rect.minY), control: CGPoint(x: rect.minX - rect.width * 0.45, y: rect.maxY * 0.7))
        path.closeSubpath()
        return path
    }
}

#Preview("Party Standard") {
    ZStack {
        PartyBaseArt(unit: 100).scaleEffect(y: 0.5).offset(y: 100)
        PartyPoleArt(unit: 100)
        PartyBannerArt(unit: 100)
        PartyFiguresArt(
            unit: 100,
            heroes: [Color.blue, .green, .orange, .purple, .teal].map { PartyHero(id: UUID(), color: $0) },
            portraits: [:]
        )
    }
    .padding(40)
    .background(.green.opacity(0.4))
}
