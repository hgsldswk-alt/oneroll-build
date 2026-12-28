import CoreImage
import UIKit
import XCTest
@testable import OneRoll

final class FilmTests: XCTestCase {
    private let date = Date(timeIntervalSince1970: 1_723_968_000)

    private func chart() -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let size = CGSize(width: 240, height: 160)
        return UIGraphicsImageRenderer(size: size, format: format).image { renderer in
            for row in 0..<4 {
                for col in 0..<6 {
                    let x = CGFloat(col) / 5
                    let color: UIColor
                    if row == 0 { color = UIColor(white: x, alpha: 1) }
                    else {
                        color = UIColor(hue: CGFloat(col) / 6, saturation: 0.62,
                                        brightness: CGFloat(row) * 0.3, alpha: 1)
                    }
                    color.setFill()
                    renderer.fill(CGRect(x: CGFloat(col * 40), y: CGFloat(row * 40), width: 40, height: 40))
                }
            }
        }
    }

    func testEightCategoriesOfTenStocks() {
        XCTAssertEqual(Film.categories.count, 8)
        XCTAssertEqual(Set(Film.categories).count, 8)
        XCTAssertEqual(Set(Film.all.prefix(4).map(\.category)).count, 4)
        for category in Film.categories.indices {
            let group = Film.all.filter { $0.category == category }
            XCTAssertEqual(group.count, 10, Film.categories[category])
        }
    }

    func testPresetsAndAdjustmentRanges() {
        let films = Film.all
        XCTAssertEqual(films.count, 80)
        XCTAssertEqual(Set(films.map(\.name)).count, films.count)
        XCTAssertEqual(Set(films.map(\.tone)).count, films.count)
        XCTAssertEqual(Set(films.map(\.texture)).count, films.count)
        for (index, film) in films.enumerated() {
            XCTAssertEqual(film.id, index)
            XCTAssertTrue(Film.categories.indices.contains(film.category))
            XCTAssertTrue((50...1600).contains(film.iso))
            let tone = film.tone
            XCTAssertTrue((0.8...1.5).contains(tone.contrast))
            XCTAssertTrue((0...1.5).contains(tone.chroma))
            for cast in [tone.warmth, tone.tint, tone.teal] {
                XCTAssertTrue((-1...1).contains(cast))
            }
            XCTAssertTrue((0...0.2).contains(tone.toe))
            XCTAssertTrue((0...0.2).contains(tone.shoulder))
            let stock = film.texture
            for value in [stock.grain, stock.glow, stock.corners, stock.leak] {
                XCTAssertTrue((0...0.6).contains(value))
            }
            XCTAssertTrue((0...0.004).contains(stock.fringe))
        }
        XCTAssertEqual(Edit.stampNames.count, 7)
        XCTAssertEqual(Edit.frameNames.count, 9)
    }

    func testEveryEmulsionGivesDifferentPixelsWithoutNoiseOrStamps() throws {
        let source = chart()
        let edit = Edit(grain: 0, leak: 0, stamp: 0)
        var seen = Set<Data>()
        var cubes = Set<Data>()
        for film in Film.all {
            let cube = FilmEngine.cube(film)
            XCTAssertEqual(cube.count, 32 * 32 * 32 * 4 * MemoryLayout<Float>.stride)
            XCTAssertTrue(cubes.insert(cube).inserted, film.name)
            let print = try XCTUnwrap(FilmEngine.render(source, film: film, edit: edit, date: date, format: 0))
            XCTAssertEqual(print.size, source.size)
            let cg = try XCTUnwrap(print.cgImage)
            let rgb = CIImage(cgImage: cg)
            var bytes = Data(count: cg.width * cg.height * 4)
            bytes.withUnsafeMutableBytes { (buffer: UnsafeMutableRawBufferPointer) in
                guard let address = buffer.baseAddress else { return }
                FilmEngine.context.render(rgb, toBitmap: address, rowBytes: cg.width * 4,
                                          bounds: rgb.extent, format: .RGBA8, colorSpace: CGColorSpaceCreateDeviceRGB())
            }
            XCTAssertTrue(seen.insert(bytes).inserted, film.name)
        }
    }

    func testZeroStrengthPreservesSourceAndExposureStillWorks() throws {
        let source = CIImage(cgImage: try XCTUnwrap(chart().cgImage))
        let film = Film.all[0]
        let clear = FilmEngine.preview(source, film: film, edit: Edit(strength: 0))
        XCTAssertTrue(clear === source)
        let shots = try [-2.0, 0, 2.0].map { ev -> Data in
            let print = try XCTUnwrap(FilmEngine.render(chart(), film: film, edit: Edit(strength: 0, exposure: ev, stamp: 0),
                                                        date: date, format: 0))
            return try XCTUnwrap(print.pngData())
        }
        XCTAssertEqual(Set(shots).count, 3)
    }

    func testRotatedPhotoAndTranslatedPreview() throws {
        let cg = try XCTUnwrap(chart().cgImage)
        let image = UIImage(cgImage: cg, scale: 2, orientation: .rightMirrored)
        let film = Film.all[1]
        let print = try XCTUnwrap(FilmEngine.render(image, film: film, edit: Edit(), date: date, format: 0))
        XCTAssertEqual(print.size, CGSize(width: 160, height: 240))
        XCTAssertEqual(print.imageOrientation, .up)
        let offset = CIImage(cgImage: cg).transformed(by: CGAffineTransform(translationX: -18, y: 24))
        let preview = FilmEngine.preview(offset, film: film, edit: Edit(strength: 0.5, exposure: 0.6))
        XCTAssertEqual(preview.extent, offset.extent)
        XCTAssertNotNil(FilmEngine.context.createCGImage(preview, from: offset.extent))
    }

    func testAllStampsAndFramesRender() throws {
        let source = chart()
        let film = Film.all[2]
        var stamps = Set<Data>()
        var frames = Set<Data>()
        for id in Edit.stampNames.indices {
            let stamp = PhotoFinish.render(source, film: film, edit: Edit(stamp: id), date: date, format: 0)
            XCTAssertEqual(stamp.size, source.size)
            XCTAssertTrue(stamps.insert(try XCTUnwrap(stamp.pngData())).inserted)
        }
        for id in Edit.frameNames.indices {
            let frame = PhotoFinish.render(source, film: film, edit: Edit(stamp: 0, frame: id), date: date, format: 0)
            if id != 0 { XCTAssertGreaterThan(frame.size.height, source.size.height) }
            XCTAssertTrue(frames.insert(try XCTUnwrap(frame.pngData())).inserted)
        }
        let dates = try (0...2).map { try XCTUnwrap(PhotoFinish.digitalStamp(date: date, format: $0).pngData()) }
        XCTAssertEqual(Set(dates).count, 3)
    }
}
