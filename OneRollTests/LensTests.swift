import CoreImage
import UIKit
import XCTest
@testable import OneRoll

final class LensTests: XCTestCase {
    private func chart() -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let size = CGSize(width: 320, height: 240)
        return UIGraphicsImageRenderer(size: size, format: format).image { context in
            UIColor(white: 0.14, alpha: 1).setFill()
            context.fill(CGRect(origin: .zero, size: size))
            for i in 0..<10 {
                UIColor(hue: CGFloat(i) / 10, saturation: 0.82, brightness: 0.71, alpha: 1).setFill()
                context.fill(CGRect(x: CGFloat(i * 32), y: 0, width: 16, height: size.height))
            }
            UIColor.white.setFill()
            for point in [CGPoint(x: 72, y: 40), CGPoint(x: 156, y: 123), CGPoint(x: 248, y: 194)] {
                context.cgContext.fillEllipse(in: CGRect(origin: point, size: CGSize(width: 8, height: 8)))
            }
        }
    }

    private func pixels(_ cg: CGImage) -> Data {
        let image = CIImage(cgImage: cg)
        var bytes = Data(count: cg.width * cg.height * 4)
        bytes.withUnsafeMutableBytes { (raw: UnsafeMutableRawBufferPointer) in
            guard let address = raw.baseAddress else { return }
            FilmEngine.context.render(image, toBitmap: address, rowBytes: cg.width * 4, bounds: image.extent,
                                      format: .RGBA8, colorSpace: CGColorSpaceCreateDeviceRGB())
        }
        return bytes
    }

    func testEveryLensProducesDistinctPixelsAndMatchesTheViewfinder() throws {
        XCTAssertEqual(Lens.names.count, 7)
        XCTAssertEqual(Set(Lens.names).count, 7)
        let photo = chart()
        let input = CIImage(cgImage: try XCTUnwrap(photo.cgImage))
        let film = Film.all[0]
        var seen = Set<Data>()
        for id in Lens.names.indices {
            let edit = Edit(strength: 0.9, exposure: 0.25, grain: 0, leak: 0, stamp: 0, lens: id)
            let preview = FilmEngine.preview(input, film: film, edit: edit)
            XCTAssertEqual(preview.extent, input.extent)
            let cg = try XCTUnwrap(FilmEngine.context.createCGImage(preview, from: input.extent))
            let print = try XCTUnwrap(FilmEngine.render(photo, film: film, edit: edit, date: Date(), format: 0))
            XCTAssertEqual(print.size, photo.size)
            let expected = pixels(cg)
            let actual = pixels(try XCTUnwrap(print.cgImage))
            XCTAssertTrue(seen.insert(actual).inserted, Lens.names[id])
            XCTAssertEqual(expected.count, actual.count)
            var error = 0
            for (a, b) in zip(expected, actual) { error += abs(Int(a) - Int(b)) }
            XCTAssertLessThan(Double(error) / Double(expected.count), 2, Lens.names[id])
        }
    }

    func testTranslatedImagesAndZeroStrengthBypass() throws {
        let native = CIImage(cgImage: try XCTUnwrap(chart().cgImage))
        let shifted = native.transformed(by: CGAffineTransform(translationX: 31, y: -19))
        XCTAssertTrue(Lens.apply(shifted, id: 0, amount: 1) === shifted)
        for id in Lens.names.indices {
            let bypass = FilmEngine.preview(shifted, film: Film.all[1], edit: Edit(strength: 0, lens: id))
            XCTAssertTrue(bypass === shifted)
            let result = Lens.apply(shifted, id: id, amount: 1)
            XCTAssertEqual(result.extent, shifted.extent)
            XCTAssertNotNil(FilmEngine.context.createCGImage(result, from: shifted.extent))
        }
    }
}
