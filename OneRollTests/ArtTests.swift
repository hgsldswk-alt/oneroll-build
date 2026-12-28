import UIKit
import XCTest
@testable import OneRoll

final class ArtTests: XCTestCase {
    func testEveryArtImagesetLoadsFromApplicationBundle() {
        let names = [
            "CameraBody", "TabRail", "FinderCoast", "Shutter",
            "DevelopTank", "MemoryStack", "FilmCase", "FilmSpool",
            "Leather", "BrushedSilver", "FilmBase", "FilmEdge", "PrintPaper",
            "MiniLeather", "MiniSilver", "MiniFilmEdge", "MiniCanister"
        ] + Film.categories.indices.map { "Canister\($0)" } + (1...6).map { "sample\($0)" }

        for name in names {
            autoreleasepool {
                let image = UIImage(named: name, in: Bundle.main, compatibleWith: nil)
                XCTAssertNotNil(image?.cgImage, "Unreadable imageset in OneRoll.app: \(name)")
            }
        }
    }

    func testCameraRegistrationOnPhoneAndPad() {
        for size in [CGSize(width: 375, height: 647), CGSize(width: 393, height: 759),
                     CGSize(width: 430, height: 839), CGSize(width: 1024, height: 1322)] {
            let layout = CameraLayout(size: size)
            let railTop = size.height - layout.railHeight
            let bayHalfHeight = layout.nativeHeight * 0.241 / 2
            XCTAssertLessThanOrEqual(layout.width, size.width)
            XCTAssertGreaterThanOrEqual(layout.railHeight * 0.59, 44)
            XCTAssertLessThan(layout.finder.maxX, layout.counterCenter.x - layout.width * 0.125)
            XCTAssertLessThan(layout.finder.maxY, layout.nativeHeight * 0.50)
            XCTAssertLessThan(layout.shutterCenter.y + layout.shutterSide / 2,
                              layout.bayCenter.y - bayHalfHeight)
            XCTAssertLessThan(layout.bayCenter.y + bayHalfHeight, railTop)
        }
    }

    func testFocusAccountsForSensorCrop() {
        let window = CGSize(width: 200, height: 160)
        let origin = CameraLayout.focus(.zero, in: window, aspect: 0.75)
        XCTAssertEqual(origin.x, 0, accuracy: 0.0001)
        XCTAssertEqual(origin.y, 0.2, accuracy: 0.0001)
        let center = CameraLayout.focus(CGPoint(x: 100, y: 80), in: window, aspect: 4.0 / 3)
        XCTAssertEqual(center, CGPoint(x: 0.5, y: 0.5))
    }
}
