import SwiftUI
import Testing
@testable import AcervoDesign
@testable import AcervoKit

/// Navigation and zoom transitions lay views out at zero size for a frame.
@Suite("Formas") struct ShapeTests {
    nonisolated static let sizes: [CGSize] = [.zero, CGSize(width: 0, height: 40), CGSize(width: 40, height: 0), CGSize(width: 0.4, height: 0.4), CGSize(width: 3, height: 2), CGSize(width: 170, height: 240)]

    @Test(arguments: sizes) func filmSurvives(_ size: CGSize) {
        let r = CGRect(origin: .zero, size: size)
        for band in [CGFloat(0), 0.2, 12] { for v in [false, true] { _ = FilmBase(band: band, holesStart: 0.4, isVertical: v).path(in: r) } }
    }

    @Test(arguments: sizes) func paperShapesSurvive(_ size: CGSize) {
        let r = CGRect(origin: .zero, size: size)
        _ = Barcode(seed: 3).path(in: r)
        _ = PerforatedEdge(tooth: 0).path(in: r)
        _ = PerforatedEdge(tooth: 2).path(in: r)
        _ = ScissorCut(seed: 3, amount: 0).path(in: r)
        _ = ScissorCut(seed: 3, amount: -1).path(in: r)
        _ = CartridgeShape(corner: 4, foot: 6).path(in: r)
        _ = FloppyShape(corner: 4, cut: 6).path(in: r)
        _ = TagShape(cut: 4, hole: 1).path(in: r)
        _ = Waves().path(in: r)
    }

    @Test(arguments: ItemKind.allCases) func everyObjectRendersAtAnyWidth(_ kind: ItemKind) {
        for width in [CGFloat(0), 1, 24, 170, 420] {
            let model = CardModel(id: UUID(), kind: kind, title: "Um título comprido o bastante para quebrar em duas linhas", subtitle: "Autoria")
            let r = ImageRenderer(content: ObjectView(model, width: width))
            r.scale = 1
            #expect(width < 20 || r.cgImage != nil)
        }
    }
}
