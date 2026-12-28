import CoreImage
import ImageIO
import UIKit

enum FilmEngine {
    static let context = CIContext(options: [.cacheIntermediates: false])
    private static let cubes: NSCache<NSNumber, NSData> = {
        let cache = NSCache<NSNumber, NSData>()
        cache.countLimit = 12
        return cache
    }()
    private static let dimension = 32
    private static let noise = CIFilter(name: "CIRandomGenerator")?.outputImage

    static func cube(_ film: Film) -> Data {
        let key = NSNumber(value: film.id)
        if let cached = cubes.object(forKey: key) { return cached as Data }
        let tone = film.tone
        let axis = (0..<dimension).map { Double($0) / Double(dimension - 1) }
        var values = [Float]()
        values.reserveCapacity(dimension * dimension * dimension * 4)
        for b in axis {
            for g in axis {
                for r in axis {
                    let y = r * 0.28 + g * 0.61 + b * 0.11
                    let mid = 4 * y * (1 - y)
                    let curve = y + (tone.contrast - 1) * mid * (y - 0.5)
                    let light = tone.toe + curve * (1 - tone.toe - tone.shoulder)
                    let sat = tone.chroma * (0.84 + 0.16 * mid)
                    let warm = tone.warmth * (0.045 + 0.064 * mid + 0.023 * y)
                    let tint = tone.tint * (0.044 + 0.046 * mid)
                    let cool = tone.teal * (1 - y) * (0.06 + mid * 0.07)
                    let red = light + (r - y) * sat + warm + tint * 0.5 - cool * 0.72
                    let green = light + (g - y) * sat - tint * 0.68 + cool * 0.33
                    let blue = light + (b - y) * sat - warm + tint * 0.46 + cool
                    values.append(Float(min(1, max(0, red))))
                    values.append(Float(min(1, max(0, green))))
                    values.append(Float(min(1, max(0, blue))))
                    values.append(1)
                }
            }
        }
        let data = values.withUnsafeBufferPointer { Data(buffer: $0) }
        cubes.setObject(data as NSData, forKey: key, cost: data.count)
        return data
    }

    static func preview(_ input: CIImage, film: Film, edit: Edit) -> CIImage {
        let bounds = input.extent
        guard !bounds.isEmpty, !bounds.isInfinite else { return input }
        let exposure = min(2, max(-2, edit.exposure))
        let exposed = exposure == 0 ? input : input.applyingFilter("CIExposureAdjust", parameters: ["inputEV": exposure])
        let strength = min(1, max(0, edit.strength))
        guard strength > 0 else { return exposed }
        let original = Lens.apply(exposed, id: edit.lens, amount: CGFloat(strength))
        let texture = film.texture
        let mono = film.tone.chroma == 0
        let side = min(bounds.width, bounds.height)

        let separated = fringe(original, amount: CGFloat(texture.fringe))
        var print = separated.applyingFilter("CILinearToSRGBToneCurve")
            .applyingFilter("CIColorCube", parameters: ["inputCubeDimension": dimension, "inputCubeData": cube(film)])

        let glow = halo(original, gain: CGFloat(texture.glow), radius: max(1, side * 0.012), mono: mono)
        print = glow.applyingFilter("CIScreenBlendMode", parameters: [kCIInputBackgroundImageKey: print])
        print = print.applyingFilter("CIVignette", parameters: [
            kCIInputIntensityKey: texture.corners * 1.65, kCIInputRadiusKey: 1.1
        ])
        let light = CGFloat(texture.leak * min(2, max(0, edit.leak)))
        if light > 0 {
            print = leak(print, bounds: bounds, amount: light, mono: mono, right: film.id % 2 == 1)
        }
        let density = CGFloat(texture.grain * min(2, max(0, edit.grain)))
        if density > 0, let noise {
            let scale = max(1, side / 1320)
            let vector = CIVector(x: density * 0.88, y: density * 0.12, z: 0, w: 0)
            let bias = (1 - density) / 2
            let grain = noise.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
                .cropped(to: bounds)
                .applyingFilter("CIColorMatrix", parameters: [
                    "inputRVector": vector, "inputGVector": vector, "inputBVector": vector,
                    "inputAVector": CIVector(x: 0, y: 0, z: 0, w: 0),
                    "inputBiasVector": CIVector(x: bias, y: bias, z: bias, w: 1)
                ])
            print = grain.applyingFilter("CISoftLightBlendMode", parameters: [kCIInputBackgroundImageKey: print])
        }
        let toned = print.applyingFilter("CISRGBToneCurveToLinear").cropped(to: bounds)
        if strength == 1 { return toned }
        return original.applyingFilter("CIDissolveTransition", parameters: [
            kCIInputTargetImageKey: toned, kCIInputTimeKey: strength
        ]).cropped(to: bounds)
    }

    private static func fringe(_ image: CIImage, amount: CGFloat) -> CIImage {
        let rect = image.extent
        let expand = CGAffineTransform(translationX: rect.midX, y: rect.midY)
            .scaledBy(x: 1 + amount, y: 1 + amount)
            .translatedBy(x: -rect.midX, y: -rect.midY)
        let clear = CIVector(x: 0, y: 0, z: 0, w: 0)
        let red = image.clampedToExtent().transformed(by: expand).cropped(to: rect)
            .applyingFilter("CIColorMatrix", parameters: ["inputGVector": clear, "inputBVector": clear])
        let cyan = image.applyingFilter("CIColorMatrix", parameters: ["inputRVector": clear])
        return red.applyingFilter("CIScreenBlendMode", parameters: [kCIInputBackgroundImageKey: cyan])
    }

    private static func halo(_ image: CIImage, gain: CGFloat, radius: CGFloat, mono: Bool) -> CIImage {
        let threshold = CIVector(x: 0.50, y: 1.35, z: 0.15, w: 0)
        let highlights = image.applyingFilter("CIColorMatrix", parameters: [
            "inputRVector": threshold, "inputGVector": threshold, "inputBVector": threshold,
            "inputBiasVector": CIVector(x: -1, y: -1, z: -1, w: 0)
        ]).applyingFilter("CIColorClamp", parameters: [
            "inputMinComponents": CIVector(x: 0, y: 0, z: 0, w: 0),
            "inputMaxComponents": CIVector(x: 1, y: 1, z: 1, w: 1)
        ])
        return highlights.clampedToExtent()
            .applyingFilter("CIGaussianBlur", parameters: [kCIInputRadiusKey: radius])
            .cropped(to: image.extent)
            .applyingFilter("CIColorMatrix", parameters: [
                "inputRVector": CIVector(x: gain, y: 0, z: 0, w: 0),
                "inputGVector": CIVector(x: 0, y: mono ? gain : gain * 0.42, z: 0, w: 0),
                "inputBVector": CIVector(x: 0, y: 0, z: mono ? gain : gain * 0.21, w: 0)
            ])
    }

    private static func leak(_ image: CIImage, bounds: CGRect, amount: CGFloat, mono: Bool, right: Bool) -> CIImage {
        let side = min(bounds.width, bounds.height)
        let edge = right ? bounds.maxX : bounds.minX
        let x = edge + (right ? 1 : -1) * side * 0.055
        let y = bounds.minY + bounds.height * (right ? 0.72 : 0.26)
        var result = image
        for core in [false, true] {
            let red = amount * (core ? 1.6 : 1.0)
            let green = mono ? red : red * (core ? 0.66 : 0.21)
            let blue = mono ? red : red * (core ? 0.19 : 0.08)
            let center = CIVector(x: x, y: core ? y : y + side * 0.09)
            guard let gradient = CIFilter(name: "CIRadialGradient", parameters: [
                kCIInputCenterKey: center, "inputRadius0": 0, "inputRadius1": side * (core ? 0.21 : 0.63),
                "inputColor0": CIColor(red: red, green: green, blue: blue, alpha: 1),
                "inputColor1": CIColor(red: 0, green: 0, blue: 0, alpha: 1)
            ])?.outputImage else { continue }
            result = gradient.cropped(to: bounds)
                .applyingFilter("CIScreenBlendMode", parameters: [kCIInputBackgroundImageKey: result])
        }
        return result
    }

    static func render(_ image: UIImage, film: Film, edit: Edit, date: Date, format: Int) -> UIImage? {
        let source: CIImage
        if let cg = image.cgImage { source = CIImage(cgImage: cg) }
        else if let ci = image.ciImage { source = ci }
        else { return nil }
        let upright = source.oriented(orientation(image.imageOrientation))
        let rect = upright.extent
        guard !rect.isEmpty, !rect.isInfinite else { return nil }
        let paper = CIImage(color: CIColor(red: 1, green: 1, blue: 1, alpha: 1)).cropped(to: rect)
        let print = preview(upright.composited(over: paper), film: film, edit: edit)
        guard let cg = context.createCGImage(print, from: rect) else { return nil }
        return PhotoFinish.render(UIImage(cgImage: cg), film: film, edit: edit, date: date, format: format)
    }

    private static func orientation(_ orientation: UIImage.Orientation) -> CGImagePropertyOrientation {
        switch orientation {
        case .up: return .up
        case .down: return .down
        case .left: return .left
        case .right: return .right
        case .upMirrored: return .upMirrored
        case .downMirrored: return .downMirrored
        case .leftMirrored: return .leftMirrored
        case .rightMirrored: return .rightMirrored
        @unknown default: return .up
        }
    }
}
