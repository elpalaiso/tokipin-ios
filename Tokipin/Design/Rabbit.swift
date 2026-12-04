import SwiftUI

/// The glass rabbit of UX v0.10 §4 (Figma 711:347, 228.24 × 172.12): rising from the bottom
/// right, a long left ear and a folded right ear, small eyes and a dot nose. The body takes the
/// theme's `rabbit.light` → `rabbit.dark` at 62 % with a thin light edge and a highlight at the
/// top left; eyes and nose are `rabbit.eye`. At 24 and below it is the flat folded-ear silhouette
/// in `text.primary` (`RabbitStyle`). Decoration only: hidden from VoiceOver.
struct GlassRabbit: View {
    /// Draw as the flat silhouette whatever the size (for places that need one colour).
    var forceSilhouette = false
    /// Theme to draw in; the applied theme when nil (the picker previews pass their own).
    var colors: ThemeColors?

    static let designSize = CGSize(width: 228.24, height: 172.12)

    var body: some View {
        GeometryReader { geometry in
            let scale = min(geometry.size.width / Self.designSize.width, geometry.size.height / Self.designSize.height)
            let height = Self.designSize.height * scale
            let c = colors ?? ThemeState.shared.colors
            Group {
                if forceSilhouette || RabbitStyle.isSilhouette(height: height) {
                    silhouette(c)
                } else {
                    glass(c)
                }
            }
            .frame(width: Self.designSize.width, height: Self.designSize.height)
            .scaleEffect(scale, anchor: .topLeading)
            // The design-size drawing is larger than this frame: pin its top left, which the scale keeps.
            .frame(width: Self.designSize.width * scale, height: height, alignment: .topLeading)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
        }
        .aspectRatio(Self.designSize, contentMode: .fit)
        .accessibilityHidden(true)
    }

    private func glass(_ c: ThemeColors) -> some View {
        ZStack(alignment: .topLeading) {
            glassPiece(RabbitShape.body, c, opacity: 0.62, sheenOpacity: 0.5, lineWidth: 1.8,
                       edgeMiddle: 0.12, shadowRadius: 8, shadowY: 4.8, shadowOpacity: 0.28)
            glassPiece(RabbitShape.foldedEar, c, opacity: 0.6, sheenOpacity: 0.55, lineWidth: 1.6,
                       edgeMiddle: 0.2, shadowRadius: 3.2, shadowY: 4, shadowOpacity: 0.25)
            // Highlights: a streak on the long ear and a soft one across the face.
            Ellipse().fill(.white).frame(width: 12, height: 33.6)
                .rotationEffect(.degrees(-14)).blur(radius: 2.8).opacity(0.5)
                .offset(x: 80.4, y: 13.2)
            Ellipse().fill(.white).frame(width: 56, height: 12.8)
                .rotationEffect(.degrees(-18)).blur(radius: 3.6).opacity(0.3)
                .offset(x: 52, y: 111.6)
            face(c.rabbitEye)
        }
        .frame(width: Self.designSize.width, height: Self.designSize.height, alignment: .topLeading)
    }

    private func glassPiece(_ shape: Path, _ c: ThemeColors, opacity: Double, sheenOpacity: Double, lineWidth: CGFloat,
                            edgeMiddle: Double, shadowRadius: CGFloat, shadowY: CGFloat, shadowOpacity: Double) -> some View {
        let box = shape.boundingRect
        return ZStack {
            shape.fill(LinearGradient(colors: [c.rabbitLight, c.rabbitDark],
                                      startPoint: UnitPoint(x: 0.5, y: box.minY / Self.designSize.height),
                                      endPoint: UnitPoint(x: 0.5, y: box.maxY / Self.designSize.height)))
                .opacity(opacity)
            shape.fill(LinearGradient(stops: [.init(color: .white.opacity(0.9), location: 0),
                                              .init(color: .white.opacity(0), location: 0.55)],
                                      startPoint: .topLeading, endPoint: .bottomTrailing))
                .opacity(sheenOpacity)
            shape.stroke(LinearGradient(stops: [.init(color: .white.opacity(0.9), location: 0),
                                                .init(color: .white.opacity(edgeMiddle), location: 0.6),
                                                .init(color: .white.opacity(0.405), location: 1)],
                                        startPoint: .top, endPoint: .bottom), lineWidth: lineWidth)
        }
        .frame(width: Self.designSize.width, height: Self.designSize.height)
        .compositingGroup()
        .shadow(color: .black.opacity(shadowOpacity), radius: shadowRadius, y: shadowY)
    }

    private func face(_ color: Color) -> some View {
        ZStack(alignment: .topLeading) {
            Circle().fill(color).frame(width: 12.8, height: 12.8).offset(x: 84, y: 123.2)
            Circle().fill(color).frame(width: 12.8, height: 12.8).offset(x: 154, y: 123.2)
            Circle().fill(color).opacity(0.85).frame(width: 7.2, height: 7.2).offset(x: 121.8, y: 138.8)
        }
        .frame(width: Self.designSize.width, height: Self.designSize.height, alignment: .topLeading)
    }

    /// One colour, eyes and nose cut out (Figma "작은 크기와 단색").
    private func silhouette(_ c: ThemeColors) -> some View {
        ZStack(alignment: .topLeading) {
            RabbitShape.body.fill(c.textPrimary)
            RabbitShape.foldedEar.fill(c.textPrimary)
            face(.black).blendMode(.destinationOut)
        }
        .frame(width: Self.designSize.width, height: Self.designSize.height, alignment: .topLeading)
        .compositingGroup()
    }
}

/// UX v0.10 `rabbitStyle`.
enum RabbitStyle {
    static let silhouetteMax: CGFloat = 24

    static func isSilhouette(height: CGFloat) -> Bool { height <= silhouetteMax }
}

/// The rabbit's outlines in the 228.24 × 172.12 design space (Figma 711:349–352).
enum RabbitShape {
    static let ear = SVGPath.parse("M 0.1875 17.8094 C 0.1875 5.7294 6.5875 -0.6306 15.1075 0.0494 C 28.6275 0.7694 37.8675 15.6894 42.1475 33.4494 C 46.4275 48.4094 52.8275 72.5694 51.3875 83.2494 C 50.6675 91.0494 44.9875 94.6094 37.1475 100.8094 C 27.9075 100.8094 21.5075 90.3694 17.2675 82.5294 C 11.5475 71.8494 6.5875 54.0894 3.0275 39.8494 C 0.9075 31.3294 -0.5325 23.5294 0.1875 17.8094 Z")
        .offsetBy(dx: 68.7725, dy: -0.0088)
    static let stem = SVGPath.parse("M 0.1602 52.46 C -1.0398 34.46 4.5602 14.46 14.9602 4.86 C 22.9602 -2.34 36.5602 -1.54 42.9602 7.26 C 48.5602 15.26 46.9602 30.46 42.9602 42.46 C 39.7602 52.86 32.5602 67.26 20.5602 68.06 C 8.5602 68.06 1.3602 59.26 0.1602 52.46 Z")
        .offsetBy(dx: 143.4395, dy: 33.54)
    static let torso = SVGPath.parse("M 0 77.52 C 13.48 46.24 53.32 10.68 98.84 3.56 C 113.04 0.72 125.12 0 133.68 0 C 168.52 0 203.36 19.92 228.24 50.52 L 228.24 77.52 L 0 77.52 Z")
        .offsetBy(dx: 0, dy: 94.6006)
    static let foldedEar = SVGPath.parse("M 0 9.5619 C 6.8 -0.8381 23.6 -3.2381 36.8 4.7619 C 51.2 13.5619 61.6 31.9619 60.8 47.1619 C 60.4 56.7619 52.8 60.7619 45.2 55.9619 C 31.2 47.1619 12.8 29.5619 0 9.5619 Z")
        .offsetBy(dx: 158.4004, dy: 28.8379)

    /// Ear, ear root and body as one outline, so the edge light runs only around the outside.
    static let body: Path = ear.union(stem).union(torso)
}

/// Absolute M / L / C / Z path data, as Figma exports `vectorPaths`.
enum SVGPath {
    static func parse(_ data: String) -> Path {
        var path = Path()
        var tokens = data.split(separator: " ").map(String.init)[...]
        func number() -> CGFloat { CGFloat(Double(tokens.popFirst() ?? "0") ?? 0) }
        func point() -> CGPoint { let x = number(); return CGPoint(x: x, y: number()) }
        while let command = tokens.popFirst() {
            switch command {
            case "M": path.move(to: point())
            case "L": path.addLine(to: point())
            case "C":
                let c1 = point(), c2 = point()
                path.addCurve(to: point(), control1: c1, control2: c2)
            case "Z": path.closeSubpath()
            default: break
            }
        }
        return path
    }
}

extension Path {
    func offsetBy(dx: CGFloat, dy: CGFloat) -> Path {
        applying(CGAffineTransform(translationX: dx, y: dy))
    }
}
