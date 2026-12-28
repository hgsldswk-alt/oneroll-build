import UIKit

enum PrintStock {
    static let paper = UIImage(named: "PrintPaper")
    static let film = UIImage(named: "FilmBase")
    private static let edge = UIImage(named: "FilmEdge")

    static func drawFilm(in box: CGRect, edgeHeight: CGFloat, context: CGContext) {
        film?.draw(in: box)
        context.saveGState()
        defer { context.restoreGState() }
        context.translateBy(x: box.minX, y: box.minY)
        let band = CGSize(width: box.width, height: edgeHeight)
        drawEdge(size: band, context: context)
        context.translateBy(x: 0, y: box.height)
        context.scaleBy(x: 1, y: -1)
        drawEdge(size: band, context: context)
    }

    static func drawEdge(size: CGSize, context: CGContext) {
        guard let edge, size.height > 0, edge.size.height > 0 else { return }
        let width = max(1, ceil(size.height * edge.size.width / edge.size.height))
        context.saveGState()
        defer { context.restoreGState() }
        context.clip(to: CGRect(origin: .zero, size: size))
        var x: CGFloat = 0
        while x < size.width {
            edge.draw(in: CGRect(x: x, y: 0, width: width, height: size.height))
            x += width
        }
    }
}

enum ContactSheet {
    private static let width: CGFloat = 2400
    private static let margin: CGFloat = 68
    private static let paper = UIColor(red: 0.973, green: 0.947, blue: 0.884, alpha: 1)
    private static let ink = UIColor(red: 0.115, green: 0.092, blue: 0.081, alpha: 1)
    private static let amber = UIColor(red: 1, green: 0.566, blue: 0.243, alpha: 1)
    private static let orange = UIColor(red: 0.926, green: 0.301, blue: 0.081, alpha: 1)

    struct Layout {
        let columns, rows: Int
        let step, pictureHeight, perforation, captionHeight: CGFloat
        let gap: CGFloat = 24
        let top: CGFloat = 250
        var rowHeight: CGFloat { perforation * 2 + pictureHeight + captionHeight }
        var bottom: CGFloat { top + CGFloat(rows) * (rowHeight + gap) - gap }

        init(photos: [UIImage]) {
            switch photos.count {
            case ...1: columns = 1
            case 2...4: columns = 2
            case 5...12: columns = 3
            case 13...20: columns = 4
            case 21...30: columns = 5
            default: columns = 6
            }
            rows = max(1, (photos.count + columns - 1) / columns)
            step = (ContactSheet.width - ContactSheet.margin * 2 - gap) / CGFloat(columns)
            let ratios = photos.map { $0.size.height / max($0.size.width, 1) }.sorted()
            let ratio = ratios.isEmpty ? 1 : ratios[ratios.count / 2]
            pictureHeight = ((step - gap) * min(1.34, max(0.68, ratio))).rounded()
            perforation = min(96, max(42, (step * 0.092).rounded()))
            captionHeight = min(106, max(52, (step * 0.099).rounded()))
        }
    }

    static func image(roll: Roll, photos: [UIImage]) -> UIImage {
        let layout = Layout(photos: photos)
        let footer = caption(place: roll.place, note: roll.note)
        let size = CGSize(width: width, height: layout.bottom + footer.height + margin)
        let format = UIGraphicsImageRendererFormat()
        format.opaque = true
        format.scale = 1
        format.preferredRange = .standard
        return UIGraphicsImageRenderer(size: size, format: format).image { renderer in
            let context = renderer.cgContext
            let page = CGRect(origin: .zero, size: size)
            context.setFillColor(paper.cgColor)
            context.fill(page)
            PrintStock.paper?.draw(in: page)
            header(roll, in: context)
            for row in 0..<layout.rows {
                let index = row * layout.columns
                let count = min(photos.count - index, layout.columns)
                let y = layout.top + CGFloat(row) * (layout.rowHeight + layout.gap)
                let strip = CGRect(x: margin, y: y, width: layout.step * CGFloat(count) + layout.gap,
                                   height: layout.rowHeight)
                guard count > 0 else { continue }
                ribbon(strip, perforation: layout.perforation, in: context)
                for column in 0..<count {
                    let offset = index + column
                    let frame = CGRect(x: strip.minX + layout.gap + CGFloat(column) * layout.step,
                                       y: y + layout.perforation, width: layout.step - layout.gap,
                                       height: layout.pictureHeight)
                    printPhoto(photos[offset], in: frame, context: context)
                    let label = CGRect(x: frame.minX, y: frame.maxY, width: frame.width,
                                       height: layout.captionHeight)
                    edge(number: offset + 1, name: roll.film.name, rect: label)
                }
            }
            if footer.height > 0 {
                let y = layout.bottom + layout.gap
                let box = CGRect(x: margin, y: y, width: width - margin * 2, height: footer.height - layout.gap)
                context.setFillColor(ink.cgColor)
                context.fill(box)
                PrintStock.film?.draw(in: box)
                context.setFillColor(amber.cgColor)
                context.fill(CGRect(x: box.minX + 40, y: box.minY + 50, width: 16, height: box.height - 100))
                footer.text.draw(with: box.insetBy(dx: 100, dy: 42),
                                 options: [.usesLineFragmentOrigin, .usesFontLeading], context: nil)
            }
        }
    }

    static func pdf(_ image: UIImage) -> Data {
        let page = CGRect(x: 0, y: 0, width: 595, height: 842)
        return UIGraphicsPDFRenderer(bounds: page).pdfData { renderer in
            renderer.beginPage()
            image.draw(in: fitted(image, to: page.insetBy(dx: 18, dy: 18)))
        }
    }

    private static func header(_ roll: Roll, in context: CGContext) {
        let date = DateFormatter()
        date.locale = Locale(identifier: "en_US_POSIX")
        date.calendar = Calendar(identifier: .gregorian)
        date.dateFormat = "yyyy.MM.dd"
        context.setFillColor(orange.cgColor)
        context.fill(CGRect(x: margin, y: 72, width: 44, height: 116))
        line(roll.film.name, font: .systemFont(ofSize: 112, weight: .bold), color: ink,
             rect: CGRect(x: margin + 88, y: 38, width: 1420, height: 178))
        line(date.string(from: roll.date), font: .monospacedSystemFont(ofSize: 84, weight: .medium),
             color: ink, rect: CGRect(x: width - margin - 650, y: 44, width: 650, height: 178),
             trailing: true)
    }

    private static func ribbon(_ box: CGRect, perforation: CGFloat, in context: CGContext) {
        context.saveGState()
        defer { context.restoreGState() }
        let path = UIBezierPath(roundedRect: box, cornerRadius: 10)
        path.addClip()
        context.setFillColor(ink.cgColor)
        context.fill(box)
        PrintStock.drawFilm(in: box, edgeHeight: perforation, context: context)
    }

    private static func edge(number: Int, name: String, rect: CGRect) {
        let font = UIFont.monospacedSystemFont(ofSize: rect.height * 0.78, weight: .bold)
        line(String(format: "%02ld", number), font: font, color: amber, rect: rect)
        let label = CGRect(x: rect.minX + rect.height * 1.4, y: rect.minY,
                           width: rect.width - rect.height * 1.4, height: rect.height)
        line(name, font: .monospacedSystemFont(ofSize: rect.height * 0.58, weight: .medium),
             color: amber, rect: label, trailing: true)
    }

    private static func line(_ string: String, font: UIFont, color: UIColor, rect: CGRect, trailing: Bool = false) {
        let text = string as NSString
        let measured = text.size(withAttributes: [.font: font])
        let actual = font.withSize(font.pointSize * min(1, rect.width / max(1, measured.width)))
        let size = text.size(withAttributes: [.font: actual])
        let x = trailing ? rect.maxX - size.width : rect.minX
        text.draw(at: CGPoint(x: x, y: rect.midY - size.height / 2),
                  withAttributes: [.font: actual, .foregroundColor: color])
    }

    private static func caption(place: String, note: String) -> (text: NSAttributedString, height: CGFloat) {
        let result = NSMutableAttributedString(string: "")
        let place = place.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
        let note = note.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
        if !place.isEmpty {
            result.append(NSAttributedString(string: place, attributes: [
                .font: UIFont.systemFont(ofSize: 91, weight: .semibold), .foregroundColor: amber
            ]))
        }
        if !note.isEmpty {
            result.append(NSAttributedString(string: (place.isEmpty ? "" : "\n") + note, attributes: [
                .font: UIFont.systemFont(ofSize: 80, weight: .regular), .foregroundColor: paper
            ]))
        }
        guard result.length > 0 else { return (result, 0) }
        let size = CGSize(width: width - margin * 2 - 200, height: .greatestFiniteMagnitude)
        let rect = result.boundingRect(with: size, options: [.usesLineFragmentOrigin, .usesFontLeading], context: nil)
        return (result, ceil(rect.height) + 112)
    }

    private static func printPhoto(_ image: UIImage, in frame: CGRect, context: CGContext) {
        context.saveGState()
        defer { context.restoreGState() }
        UIBezierPath(roundedRect: frame, cornerRadius: 7).addClip()
        context.setFillColor(UIColor.black.cgColor)
        context.fill(frame)
        context.interpolationQuality = .high
        image.draw(in: fitted(image, to: frame))
    }

    private static func fitted(_ image: UIImage, to rect: CGRect) -> CGRect {
        let scale = min(rect.width / max(1, image.size.width), rect.height / max(1, image.size.height))
        let w = image.size.width * scale
        let h = image.size.height * scale
        return CGRect(x: rect.midX - w / 2, y: rect.midY - h / 2, width: w, height: h)
    }
}
