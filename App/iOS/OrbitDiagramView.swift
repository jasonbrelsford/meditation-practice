import SwiftUI

/// A side view of a standing figure (facing left) with the loop of points.
/// The ball glides from the last point to the current one. Layout comes from `DiagramLayout`,
/// which keeps every label clear of the dots, the loop and the other labels.
struct OrbitDiagramView: View {
    var focus: FocusPoint?
    var previous: FocusPoint?
    /// 0...1 through the current step; the ball arrives in the first part of it.
    var progress: Double
    var showLabels = true
    var naming: PointNaming = .traditional

    /// Follows the reader's text size, within what the diagram can hold.
    @ScaledMetric(relativeTo: .caption) private var labelSize: CGFloat = 12
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        GeometryReader { geo in
            let layout = DiagramLayout(size: geo.size, fontSize: min(labelSize, 18), naming: naming)
            ZStack(alignment: .topLeading) {
                Canvas { context, _ in
                    drawFigure(in: &context, layout: layout)
                    drawLoop(in: &context, layout: layout)
                    drawPoints(in: &context, layout: layout)
                }
                if let ball = ballPosition(layout) {
                    Circle()
                        .fill(RadialGradient(
                            colors: [.white, Color.accentColor, Color.accentColor.opacity(0)],
                            center: .center,
                            startRadius: 1,
                            endRadius: DiagramLayout.ballRadius
                        ))
                        .frame(width: DiagramLayout.ballRadius * 2, height: DiagramLayout.ballRadius * 2)
                        .position(ball)
                        .animation(.linear(duration: SessionPlayer.tick), value: progress)
                }
                if showLabels {
                    ForEach(layout.labels, id: \.point) { label in
                        Text(label.text)
                            .font(.system(size: layout.fontSize, weight: label.point == focus ? .bold : .regular))
                            .foregroundStyle(label.point == focus ? .primary : .secondary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.5)
                            .frame(width: label.rect.width, height: label.rect.height,
                                   alignment: label.side == .left || label.side == .farLeft ? .trailing : .leading)
                            .position(x: label.rect.midX, y: label.rect.midY)
                    }
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(focus.map { "Attention at \($0.name), \($0.plainName)" } ?? "Diagram of the points")
    }

    // MARK: Drawing

    private func path(_ commands: [BodyFigure.PathCommand], _ layout: DiagramLayout, closed: Bool = true) -> Path {
        var path = Path()
        for command in commands {
            switch command {
            case let .move(x, y):
                path.move(to: layout.convert(x, y))
            case let .line(x, y):
                path.addLine(to: layout.convert(x, y))
            case let .curve(x1, y1, x2, y2, x, y):
                path.addCurve(to: layout.convert(x, y), control1: layout.convert(x1, y1), control2: layout.convert(x2, y2))
            }
        }
        if closed { path.closeSubpath() }
        return path
    }

    private func drawFigure(in context: inout GraphicsContext, layout: DiagramLayout) {
        let dark = colorScheme == .dark
        let fill = GraphicsContext.Shading.color(dark ? Color.white.opacity(0.13) : Color.black.opacity(0.08))
        let edge = GraphicsContext.Shading.color(dark ? Color.white.opacity(0.32) : Color.black.opacity(0.24))
        let body = path(BodyFigure.body, layout)
        let arm = path(BodyFigure.arm, layout)
        context.fill(body, with: fill)
        // The arm is the body's tone at the shoulder and a little darker lower down,
        // so it grows out of the shoulder instead of sitting on top of the body.
        let tint = dark ? Color.white.opacity(0.09) : Color.black.opacity(0.06)
        context.fill(arm, with: .linearGradient(
            Gradient(colors: [tint.opacity(0), tint]),
            startPoint: layout.convert(0, 106),
            endPoint: layout.convert(0, 146)
        ))
        // The body's edge, hidden where the arm hangs in front of it.
        context.drawLayer { layer in
            layer.clip(to: arm, options: .inverse)
            layer.stroke(body, with: edge, lineWidth: 1)
        }
        context.stroke(path(BodyFigure.armEdge, layout, closed: false), with: edge,
                       style: StrokeStyle(lineWidth: 1, lineCap: .round))
        context.stroke(path(BodyFigure.thumb, layout, closed: false),
                       with: .color(dark ? Color.white.opacity(0.18) : Color.black.opacity(0.14)),
                       style: StrokeStyle(lineWidth: 1, lineCap: .round))
    }

    private func drawLoop(in context: inout GraphicsContext, layout: DiagramLayout) {
        let path = Self.closedSpline(through: layout.loopPoints)
        context.stroke(path, with: .color(Color.accentColor.opacity(0.45)), style: StrokeStyle(lineWidth: 3, lineCap: .round))
    }

    private func drawPoints(in context: inout GraphicsContext, layout: DiagramLayout) {
        for p in FocusPoint.allCases {
            let c = layout.position(of: p)
            let active = p == focus
            let r = active ? DiagramLayout.activeDotRadius : DiagramLayout.dotRadius
            let rect = CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2)
            let color: Color = p.isOnOrbit ? .accentColor : .orange
            context.fill(Path(ellipseIn: rect), with: .color(active ? color : color.opacity(0.75)))
        }
    }

    // MARK: Ball

    private func ballPosition(_ layout: DiagramLayout) -> CGPoint? {
        guard let focus else { return nil }
        let end = layout.position(of: focus)
        guard let previous, previous != focus else { return end }
        let start = layout.position(of: previous)
        // Arrive during the first 30% of the step, easing in like a ball sliding into place.
        let raw = min(1, progress / 0.3)
        let t = 1 - pow(1 - raw, 3)
        return CGPoint(x: start.x + (end.x - start.x) * t, y: start.y + (end.y - start.y) * t)
    }

    /// A smooth closed curve through the points (Catmull-Rom converted to cubic Béziers).
    static func closedSpline(through pts: [CGPoint]) -> Path {
        var path = Path()
        guard pts.count > 2 else { return path }
        let n = pts.count
        path.move(to: pts[0])
        for i in 0..<n {
            let p0 = pts[(i - 1 + n) % n]
            let p1 = pts[i]
            let p2 = pts[(i + 1) % n]
            let p3 = pts[(i + 2) % n]
            let c1 = CGPoint(x: p1.x + (p2.x - p0.x) / 6, y: p1.y + (p2.y - p0.y) / 6)
            let c2 = CGPoint(x: p2.x - (p3.x - p1.x) / 6, y: p2.y - (p3.y - p1.y) / 6)
            path.addCurve(to: p2, control1: c1, control2: c2)
        }
        if closed { path.closeSubpath() }
        return path
    }
}

#Preview {
    OrbitDiagramView(focus: .mingmen, previous: .weilu, progress: 0.15)
        .frame(height: 480)
        .padding()
}
