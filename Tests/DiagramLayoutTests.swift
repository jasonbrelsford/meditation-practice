import CoreGraphics
import XCTest
@testable import MeditationPractice

/// The point diagram must never draw a label over another label, a dot or the loop,
/// on small and large iPhones and with larger text sizes.
final class DiagramLayoutTests: XCTestCase {

    private let widths: [CGFloat] = [320, 375, 393, 430]
    private let heights: [CGFloat] = [280, 360, 440, 540, 640]
    private let fonts: [CGFloat] = [11, 12, 14, 16, 18]

    func testNoLabelOverlapsAnythingAtAnySize() {
        for w in widths {
            for h in heights {
                for f in fonts {
                    for naming in [PointNaming.traditional, .plain] {
                        let layout = DiagramLayout(size: CGSize(width: w, height: h), fontSize: f, naming: naming)
                        let where_ = "\(Int(w))x\(Int(h)) font \(f) \(naming.rawValue)"
                        let dots = FocusPoint.allCases.map { layout.position(of: $0) }
                        XCTAssertTrue(
                            DiagramLayout.isClear(layout.labels, dots: dots, loop: layout.loopSamples()),
                            "Labels collide at \(where_)"
                        )
                        for label in layout.labels {
                            XCTAssertGreaterThanOrEqual(label.rect.minX, 0, "\(label.point) leaves the left edge at \(where_)")
                            XCTAssertLessThanOrEqual(label.rect.maxX, w + 0.01, "\(label.point) leaves the right edge at \(where_)")
                            XCTAssertGreaterThanOrEqual(label.rect.minY, 0, "\(label.point) leaves the top at \(where_)")
                            XCTAssertLessThanOrEqual(label.rect.maxY, h + 0.01, "\(label.point) leaves the bottom at \(where_)")
                        }
                    }
                }
            }
        }
    }

    func testLabelsKeepAReadableSizeOnPhones() {
        // On a normal session screen the labels should not need to shrink below 11 points.
        for w in [CGFloat(375), 393, 430] {
            let layout = DiagramLayout(size: CGSize(width: w, height: 420), fontSize: 12, naming: .traditional)
            XCTAssertGreaterThanOrEqual(layout.fontSize, 11, "Labels shrank to \(layout.fontSize) at \(Int(w)) wide")
        }
    }

    func testEveryPointSitsOnItsSideOfTheBody() {
        let center = (BodyFigure.figureMinX + BodyFigure.figureMaxX) / 2
        for p: FocusPoint in [.shangDantian, .zhongDantian, .xiaDantian, .laogong] {
            XCTAssertLessThan(BodyFigure.position(p).x, center, "\(p) belongs on the front")
        }
        for p: FocusPoint in [.yuzhen, .dazhui, .mingmen, .weilu] {
            XCTAssertGreaterThan(BodyFigure.position(p).x, center, "\(p) belongs on the back")
        }
        XCTAssertLessThan(BodyFigure.position(.baihui).y, BodyFigure.position(.shangDantian).y, "The crown is the highest point")
        XCTAssertGreaterThan(BodyFigure.position(.yongquan).y, BodyFigure.position(.huiyin).y, "The soles are the lowest point")
    }
}
