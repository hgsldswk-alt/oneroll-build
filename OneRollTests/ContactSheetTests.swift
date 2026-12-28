import XCTest
import UIKit
@testable import OneRoll

final class ContactSheetTests: XCTestCase {
    private func sample(width: CGFloat = 60, height: CGFloat = 80) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let size = CGSize(width: width, height: height)
        return UIGraphicsImageRenderer(size: size, format: format).image { context in
            UIColor.systemOrange.setFill()
            context.fill(CGRect(origin: .zero, size: size))
        }
    }

    func testLayoutsFitAllFramesWithoutEmptyRows() {
        let photo = sample()
        for count in 1...36 {
            let layout = ContactSheet.Layout(photos: Array(repeating: photo, count: count))
            XCTAssertGreaterThanOrEqual(layout.rows * layout.columns, count)
            XCTAssertLessThan((layout.rows - 1) * layout.columns, count)
            XCTAssertGreaterThan(layout.step - layout.gap, 300)
            XCTAssertLessThan(layout.bottom, 5500)
        }
    }

    func testFullRollWithMetadataAndPrintablePDF() throws {
        let photos = Array(repeating: sample(width: 80, height: 60), count: 36)
        let layout = ContactSheet.Layout(photos: photos)
        var roll = Roll(capacity: 36)
        roll.place = "京都・鴨川"
        roll.note = "初夏の夕方"
        roll.shots = photos.map { _ in Shot() }
        let sheet = ContactSheet.image(roll: roll, photos: photos)
        XCTAssertEqual(sheet.cgImage?.width, 2400)
        XCTAssertGreaterThan(sheet.size.height, layout.bottom + 250)
        let data = ContactSheet.pdf(sheet)
        let source = try XCTUnwrap(CGDataProvider(data: data as CFData))
        let pdf = try XCTUnwrap(CGPDFDocument(source))
        XCTAssertEqual(pdf.numberOfPages, 1)
        let page = try XCTUnwrap(pdf.page(at: 1))
        XCTAssertEqual(page.getBoxRect(.mediaBox).size, CGSize(width: 595, height: 842))
    }

    func testWidgetSnapshotDownsamplesAndRoundTrips() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".jpg")
        defer { try? FileManager.default.removeItem(at: url) }
        let jpeg = try XCTUnwrap(sample(width: 1200, height: 800).jpegData(compressionQuality: 0.8))
        try jpeg.write(to: url)
        let data = try XCTUnwrap(WidgetSnapshot.thumbnail(url))
        let image = try XCTUnwrap(UIImage(data: data))
        XCTAssertEqual(image.size.width, 600)
        XCTAssertEqual(image.size.height, 400)
        let snapshot = WidgetSnapshot(remaining: 14, capacity: 24, filmID: 2, memories: [data])
        let raw = try PropertyListEncoder().encode(snapshot)
        let restored = try PropertyListDecoder().decode(WidgetSnapshot.self, from: raw)
        XCTAssertEqual(restored.remaining, 14)
        XCTAssertEqual(restored.capacity, 24)
        XCTAssertEqual(restored.filmID, 2)
        XCTAssertEqual(restored.memories, [data])
    }
}
