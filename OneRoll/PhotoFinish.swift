import UIKit

enum PhotoFinish {
    private static let amber = UIColor(red: 1, green: 0.57, blue: 0.16, alpha: 1)
    private static let ink = UIColor(white: 0.075, alpha: 1)

    private static func dateText(_ date: Date, format: Int, longYear: Bool = false) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        let year = longYear ? "yyyy" : "yy"
        formatter.dateFormat = format == 1 ? "MM.dd." + year : (format == 2 ? "dd.MM." + year : year + ".MM.dd")
        return formatter.string(from: date)
    }

    static func digitalStamp(date: Date, format: Int) -> UIImage {
        let text = dateText(date, format: format, longYear: true) as NSString
        let font = UIFont.monospacedDigitSystemFont(ofSize: 69, weight: .medium)
        let size = text.size(withAttributes: [.font: font])
        let point = CGPoint(x: (420 - size.width) / 2, y: (92 - size.height) / 2)
        let renderer = UIGraphicsImageRendererFormat()
        renderer.scale = 2
        renderer.opaque = false
        return UIGraphicsImageRenderer(size: CGSize(width: 420, height: 92), format: renderer).image { output in
            let c = output.cgContext
            c.setShadow(offset: CGSize(width: 0, height: 2), blur: 9, color: ink.cgColor)
            text.draw(at: point, withAttributes: [.font: font, .foregroundColor: amber])
            c.setShadow(offset: .zero, blur: 5, color: amber.withAlphaComponent(0.55).cgColor)
            let gold = UIColor(red: 1, green: 0.86, blue: 0.64, alpha: 1)
            text.draw(at: point, withAttributes: [.font: font, .foregroundColor: gold])
        }
    }

    static func render(_ image: UIImage, film: Film, edit: Edit, date: Date, format: Int) -> UIImage {
        if edit.stamp == 0, edit.frame == 0 { return image }
        let unit = min(image.size.width, image.size.height) / 1000
        let inset: (sides: CGFloat, top: CGFloat, bottom: CGFloat)
        let paper: UIColor
        switch edit.frame {
        case 1:
            inset = (46, 46, 46)
            paper = .white
        case 2:
            inset = (40, 40, 40)
            paper = .black
        case 3:
            inset = (63, 65, 218)
            paper = UIColor(red: 0.98, green: 0.973, blue: 0.94, alpha: 1)
        case 4:
            inset = (28, 90, 90)
            paper = UIColor(red: 0.083, green: 0.066, blue: 0.057, alpha: 1)
        case 5:
            inset = (0, 122, 122)
            paper = .black
        case 6:
            inset = (61, 61, 61)
            paper = UIColor(red: 0.92, green: 0.86, blue: 0.74, alpha: 1)
        case 7:
            inset = (55, 55, 55)
            paper = UIColor(white: 0.93, alpha: 1)
        case 8:
            inset = (91, 91, 194)
            paper = UIColor(white: 0.985, alpha: 1)
        default:
            inset = (0, 0, 0)
            paper = .white
        }
        let rect = CGRect(x: (inset.sides * unit).rounded(), y: (inset.top * unit).rounded(),
                          width: image.size.width, height: image.size.height)
        let size = CGSize(width: rect.maxX + rect.minX, height: rect.maxY + (inset.bottom * unit).rounded())
        let renderer = UIGraphicsImageRendererFormat()
        renderer.scale = 1
        renderer.opaque = true
        renderer.preferredRange = .standard
        return UIGraphicsImageRenderer(size: size, format: renderer).image { output in
            let c = output.cgContext
            let bounds = CGRect(origin: .zero, size: size)
            c.setFillColor(paper.cgColor)
            c.fill(bounds)
            switch edit.frame {
            case 3, 6, 7, 8:
                PrintStock.paper?.draw(in: bounds, blendMode: .multiply, alpha: edit.frame == 6 ? 1 : 0.55)
            case 4:
                PrintStock.drawFilm(in: bounds, edgeHeight: (50 * unit).rounded(), context: c)
            default:
                break
            }
            c.saveGState()
            if edit.frame == 7 { UIBezierPath(roundedRect: rect, cornerRadius: unit * 75).addClip() }
            if edit.frame == 3 {
                c.setShadow(offset: CGSize(width: 0, height: unit * 2), blur: unit * 5, color: ink.cgColor)
            }
            image.draw(in: rect)
            c.restoreGState()
            switch edit.frame {
            case 4:
                edgeText(rect: rect, unit: unit, film: film)
            case 8:
                gallery(rect: rect, unit: unit, film: film)
            default:
                break
            }
            if edit.stamp != 0 {
                stamp(c, rect: rect, unit: unit, style: edit.stamp, date: date, format: format)
            }
        }
    }

    private static func edgeText(rect: CGRect, unit: CGFloat, film: Film) {
        let small = UIFont.monospacedSystemFont(ofSize: 22 * unit, weight: .bold)
        let label = film.name + "   /   ISO \(film.iso)"
        draw(label, at: CGPoint(x: rect.minX, y: 55 * unit), font: small, color: amber)
        draw("35 MM", at: CGPoint(x: rect.maxX - 75 * unit, y: rect.maxY + 6 * unit),
             font: small, color: amber)
    }

    private static func gallery(rect: CGRect, unit: CGFloat, film: Film) {
        let y = rect.maxY + 53 * unit
        draw(film.name, at: CGPoint(x: rect.minX, y: y),
             font: .systemFont(ofSize: 36 * unit, weight: .semibold), color: ink)
        draw("35 MM    /    ISO \(film.iso)", at: CGPoint(x: rect.minX, y: y + 54 * unit),
             font: .monospacedSystemFont(ofSize: 18 * unit, weight: .regular), color: .darkGray)
    }

    private static func stamp(_ c: CGContext, rect: CGRect, unit: CGFloat, style: Int, date: Date, format: Int) {
        let width = min(290 * unit, rect.width * 0.29)
        let x = rect.maxX - 26 * unit - width
        let y = rect.maxY - 26 * unit - width * 92 / 420
        if style == 1 {
            digitalStamp(date: date, format: format)
                .draw(in: CGRect(x: x, y: y, width: width, height: width * 92 / 420))
            return
        }
        let string = dateText(date, format: format)
        c.saveGState()
        defer { c.restoreGState() }
        if style == 5 {
            c.translateBy(x: rect.maxX - 88 * unit, y: rect.maxY - 47 * unit)
            c.rotate(by: -.pi / 2)
        } else {
            c.translateBy(x: x, y: y)
        }
        c.scaleBy(x: unit, y: unit)
        let box = CGRect(x: 0, y: 0, width: 277, height: 62)
        let font = UIFont.monospacedSystemFont(ofSize: 46, weight: .semibold)
        let origin = CGPoint(x: 17, y: 3)
        switch style {
        case 2:
            c.setShadow(offset: CGSize(width: 1, height: 3), blur: 4, color: ink.cgColor)
            draw(string, at: origin, font: UIFont(name: "Courier-Bold", size: 48) ?? font, color: .white)
        case 3:
            c.setFillColor(UIColor(red: 1, green: 0.89, blue: 0.53, alpha: 0.95).cgColor)
            c.fill(box)
            PrintStock.paper?.draw(in: box, blendMode: .multiply, alpha: 1)
            draw(string, at: origin, font: font, color: ink)
            c.translateBy(x: box.maxX, y: box.minY)
            c.rotate(by: .pi / 2)
            PrintStock.drawEdge(size: CGSize(width: box.height, height: 18), context: c)
        case 4:
            c.rotate(by: -0.042)
            let seal = UIColor(red: 0.85, green: 0.17, blue: 0.07, alpha: 1)
            c.setFillColor(UIColor(white: 0.98, alpha: 0.88).cgColor)
            c.fill(box)
            PrintStock.paper?.draw(in: box, blendMode: .multiply, alpha: 0.65)
            c.setStrokeColor(seal.cgColor)
            c.setLineWidth(4)
            c.stroke(box.insetBy(dx: 3, dy: 3))
            draw(string, at: CGPoint(x: 27, y: 4), font: font, color: seal)
        case 5:
            c.setFillColor(ink.withAlphaComponent(0.85).cgColor)
            c.fill(box)
            PrintStock.film?.draw(in: box)
            draw(string, at: CGPoint(x: 27, y: 4), font: font, color: amber)
        case 6:
            let mint = UIColor(red: 0.63, green: 1, blue: 0.51, alpha: 1)
            c.setShadow(offset: .zero, blur: 9, color: UIColor.green.cgColor)
            draw(string, at: origin, font: font, color: mint)
        default:
            break
        }
    }

    private static func draw(_ text: String, at origin: CGPoint, font: UIFont, color: UIColor) {
        (text as NSString).draw(at: origin, withAttributes: [.font: font, .foregroundColor: color])
    }
}
