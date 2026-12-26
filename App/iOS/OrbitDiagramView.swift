import SwiftUI

/// A side view of the loop of points, facing left: front of the body on the left, back on the right.
/// The ball glides from the last point to the current one.
struct OrbitDiagramView: View {
    var focus: FocusPoint?
    var previous: FocusPoint?
    /// 0...1 through the current step; the ball arrives in the first part of it.
    var progress: Double
    var showLabels = true
    var naming: PointNaming = .traditional

    var body: some View {
        GeometryReader { geo in
            let size = geo.size
            ZStack {
                Canvas { context, canvasSize in
                    drawFigure(in: &context, size: canvasSize)
                    drawLoop(in: &context, size: canvasSize)
                    drawPoints(in: &context, size: canvasSize)
                }
                if let ballPoint = ballPosition(in: size) {
                    Circle()
                        .fill(RadialGradient(
                            colors: [.white, Color.accentColor, Color.accentColor.opacity(0)],
                            center: .center,
                            startRadius: 1,
                            endRadius: 18
                        ))
                        .frame(width: 36, height: 36)
                        .position(ballPoint)
                        .animation(.linear(duration: SessionPlayer.tick), value: progress)
                }
                if showLabels {
                    ForEach(FocusPoint.allCases) { point in
                        label(for: point, in: size)
                    }
                }
            }
        }
        .aspectRatio(0.62, contentMode: .fit)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(focus.map { "Attention at \($0.name), \($0.plainName)" } ?? "Diagram of the points")
    }

    // MARK: Drawing

    private func point(_ p: FocusPoint, _ size: CGSize) -> CGPoint {
        let pos = p.diagramPosition
        return CGPoint(x: pos.x * size.width, y: pos.y * size.height)
    }

    private func drawFigure(in context: inout GraphicsContext, size: CGSize) {
        // A soft head and torso, only to suggest a seated body. Not anatomical.
        let head = CGRect(x: size.width * 0.27, y: size.height * 0.03, width: size.width * 0.50, height: size.height * 0.22)
        var body = Path()
        body.move(to: CGPoint(x: size.width * 0.32, y: size.height * 0.26))
        body.addCurve(
            to: CGPoint(x: size.width * 0.30, y: size.height * 0.86),
            control1: CGPoint(x: size.width * 0.10, y: size.height * 0.40),
            control2: CGPoint(x: size.width * 0.12, y: size.height * 0.80)
        )
        body.addLine(to: CGPoint(x: size.width * 0.72, y: size.height * 0.86))
        body.addCurve(
            to: CGPoint(x: size.width * 0.70, y: size.height * 0.26),
            control1: CGPoint(x: size.width * 0.92, y: size.height * 0.70),
            control2: CGPoint(x: size.width * 0.92, y: size.height * 0.36)
        )
        body.closeSubpath()
        let shade = GraphicsContext.Shading.color(.secondary.opacity(0.10))
        context.fill(Path(ellipseIn: head), with: shade)
        context.fill(body, with: shade)

        var ground = Path()
        ground.move(to: CGPoint(x: size.width * 0.2, y: size.height * 0.995))
        ground.addLine(to: CGPoint(x: size.width * 0.8, y: size.height * 0.995))
        context.stroke(ground, with: .color(.secondary.opacity(0.4)), style: StrokeStyle(lineWidth: 1, dash: [4, 4]))
    }

    private func drawLoop(in context: inout GraphicsContext, size: CGSize) {
        let pts = FocusPoint.orbit.map { point($0, size) }
        let path = Self.closedSpline(through: pts)
        context.stroke(path, with: .color(.accentColor.opacity(0.35)), style: StrokeStyle(lineWidth: 3, lineCap: .round))
    }

    private func drawPoints(in context: inout GraphicsContext, size: CGSize) {
        for p in FocusPoint.allCases {
            let c = point(p, size)
            let active = p == focus
            let r: CGFloat = active ? 9 : 5
            let rect = CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2)
            let color: Color = p.isOnOrbit ? .accentColor : .orange
            context.fill(Path(ellipseIn: rect), with: .color(active ? color : color.opacity(0.6)))
        }
    }

    private func label(for p: FocusPoint, in size: CGSize) -> some View {
        let c = point(p, size)
        let text = naming == .plain ? p.plainName : p.name
        let alignLeft = p.side == .back
        let offset: CGFloat = alignLeft ? 58 : -58
        let yNudge: CGFloat = p == .baihui ? -2 : (p == .yongquan ? -14 : 0)
        return Text(text)
            .font(.caption2.weight(p == focus ? .bold : .regular))
            .foregroundStyle(p == focus ? .primary : .secondary)
            .frame(width: 104, alignment: alignLeft ? .leading : .trailing)
            .position(x: p.side == .center ? c.x + 60 : c.x + offset, y: c.y + yNudge)
    }

    // MARK: Ball

    private func ballPosition(in size: CGSize) -> CGPoint? {
        guard let focus else { return nil }
        let end = point(focus, size)
        guard let previous, previous != focus else { return end }
        let start = point(previous, size)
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
        path.closeSubpath()
        return path
    }
}

#Preview {
    OrbitDiagramView(focus: .mingmen, previous: .weilu, progress: 0.15)
        .padding()
}
