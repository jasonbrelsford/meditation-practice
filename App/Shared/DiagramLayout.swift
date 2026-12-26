import CoreGraphics
import Foundation

/// Where everything on the point diagram goes for a given size and label font size.
///
/// The figure is scaled to fit and centered. Labels sit beside their dot, front points on the
/// left, back points on the right, and are kept inside the view. `tools/figure/render.py`
/// mirrors this math for preview pictures, and the unit tests check that no label overlaps
/// another label, a dot or the loop.
struct DiagramLayout {
    struct Label {
        let point: FocusPoint
        let text: String
        let side: BodyFigure.LabelSide
        /// The space the label may use. The text is drawn inside it, shrinking if needed.
        let rect: CGRect
    }

    static let labelGap: CGFloat = 18
    static let edgeMargin: CGFloat = 4
    /// Average character width as a share of the font size, kept on the generous side.
    static let charWidth: CGFloat = 0.6
    static let lineHeight: CGFloat = 1.3
    static let dotRadius: CGFloat = 5
    static let activeDotRadius: CGFloat = 9
    /// Half the size of the ball and its glow; labels keep clear of this around every dot.
    static let ballRadius: CGFloat = 13
    static let minimumFontSize: CGFloat = 9

    let size: CGSize
    let fontSize: CGFloat
    let scale: CGFloat
    let offset: CGPoint
    let labels: [Label]

    init(size: CGSize, fontSize: CGFloat, naming: PointNaming) {
        self.size = size
        let figureWidth = CGFloat(BodyFigure.figureMaxX - BodyFigure.figureMinX)
        let labelRoom = fontSize * Self.charWidth * 9 + Self.labelGap
        let byHeight = size.height / CGFloat(BodyFigure.unitHeight)
        let byWidth = max(0.1, (size.width - 2 * labelRoom) / figureWidth)
        let scale = max(0.1, min(byHeight, byWidth))
        self.scale = scale
        let centerX = CGFloat(BodyFigure.figureMinX + BodyFigure.figureMaxX) / 2
        let offset = CGPoint(
            x: size.width / 2 - centerX * scale,
            y: (size.height - CGFloat(BodyFigure.unitHeight) * scale) / 2
        )
        self.offset = offset

        // Shrink the label font in small steps until nothing overlaps.
        var font = fontSize
        var placed = Self.place(size: size, fontSize: font, naming: naming, scale: scale, offset: offset)
        let dots = FocusPoint.allCases.map { Self.convert(BodyFigure.position($0), scale: scale, offset: offset) }
        let samples = Self.loopSamples(of: FocusPoint.orbit.map { Self.convert(BodyFigure.position($0), scale: scale, offset: offset) })
        while font > Self.minimumFontSize && !Self.isClear(placed, dots: dots, loop: samples) {
            font -= 0.5
            placed = Self.place(size: size, fontSize: font, naming: naming, scale: scale, offset: offset)
        }
        self.fontSize = font
        self.labels = placed
    }

    private static func convert(_ p: (x: Double, y: Double), scale: CGFloat, offset: CGPoint) -> CGPoint {
        CGPoint(x: offset.x + CGFloat(p.x) * scale, y: offset.y + CGFloat(p.y) * scale)
    }

    private static func place(size: CGSize, fontSize: CGFloat, naming: PointNaming, scale: CGFloat, offset: CGPoint) -> [Label] {
        let lh = fontSize * lineHeight
        let gap = labelGap
        let margin = edgeMargin
        var labels: [Label] = []
        for point in FocusPoint.allCases {
            let c = convert(BodyFigure.position(point), scale: scale, offset: offset)
            let text = Self.text(for: point, naming: naming)
            let wanted = CGFloat(text.count) * fontSize * charWidth
            let side = BodyFigure.labelSide(point)
            var x: CGFloat
            var y: CGFloat
            var w: CGFloat
            switch side {
            case .left:
                w = max(0, min(wanted, c.x - gap - margin)); x = c.x - gap - w; y = c.y - lh / 2
            case .right:
                w = max(0, min(wanted, size.width - (c.x + gap) - margin)); x = c.x + gap; y = c.y - lh / 2
            case .aboveRight:
                w = max(0, min(wanted, size.width - (c.x + gap) - margin)); x = c.x + gap; y = c.y - lh * 0.6
            case .belowRight:
                w = max(0, min(wanted, size.width - (c.x + gap) - margin)); x = c.x + gap; y = c.y + lh * 0.15
            case .farLeft:
                // Past the toes: ends left of the whole figure, level with the dot.
                let edge = offset.x + CGFloat(BodyFigure.figureMinX) * scale - 6
                w = max(0, min(wanted, edge - margin)); x = edge - w; y = c.y - lh / 2
            }
            y = max(0, min(y, size.height - lh))
            labels.append(Label(point: point, text: text, side: side, rect: CGRect(x: x, y: y, width: w, height: lh)))
        }
        return labels
    }

    /// True when no label touches another label, the area around any dot, or the loop.
    static func isClear(_ labels: [Label], dots: [CGPoint], loop: [CGPoint]) -> Bool {
        for (i, a) in labels.enumerated() {
            for b in labels[(i + 1)...] where a.rect.intersects(b.rect) { return false }
            for d in dots {
                let r = ballRadius
                if a.rect.intersects(CGRect(x: d.x - r, y: d.y - r, width: 2 * r, height: 2 * r)) { return false }
            }
            let grown = a.rect.insetBy(dx: -1, dy: -1)
            if loop.contains(where: { grown.contains($0) }) { return false }
        }
        return true
    }

    static func text(for point: FocusPoint, naming: PointNaming) -> String {
        naming == .plain ? point.plainName : point.name
    }

    func convert(_ x: Double, _ y: Double) -> CGPoint {
        CGPoint(x: offset.x + CGFloat(x) * scale, y: offset.y + CGFloat(y) * scale)
    }

    func position(of point: FocusPoint) -> CGPoint {
        let p = BodyFigure.position(point)
        return convert(p.x, p.y)
    }

    /// The loop's control points, in view coordinates, in the order a round travels.
    var loopPoints: [CGPoint] { FocusPoint.orbit.map { position(of: $0) } }

    /// Points along the drawn loop (the same Catmull-Rom curve the view draws).
    func loopSamples(perSegment: Int = 24) -> [CGPoint] {
        Self.loopSamples(of: loopPoints, perSegment: perSegment)
    }

    static func loopSamples(of pts: [CGPoint], perSegment: Int = 24) -> [CGPoint] {
        let n = pts.count
        guard n > 2 else { return pts }
        var out: [CGPoint] = []
        for i in 0..<n {
            let p0 = pts[(i - 1 + n) % n], p1 = pts[i], p2 = pts[(i + 1) % n], p3 = pts[(i + 2) % n]
            let c1 = CGPoint(x: p1.x + (p2.x - p0.x) / 6, y: p1.y + (p2.y - p0.y) / 6)
            let c2 = CGPoint(x: p2.x - (p3.x - p1.x) / 6, y: p2.y - (p3.y - p1.y) / 6)
            for s in 0..<perSegment {
                let t = CGFloat(s) / CGFloat(perSegment)
                let mt = 1 - t
                let x = mt * mt * mt * p1.x + 3 * mt * mt * t * c1.x + 3 * mt * t * t * c2.x + t * t * t * p2.x
                let y = mt * mt * mt * p1.y + 3 * mt * mt * t * c1.y + 3 * mt * t * t * c2.y + t * t * t * p2.y
                out.append(CGPoint(x: x, y: y))
            }
        }
        return out
    }
}
