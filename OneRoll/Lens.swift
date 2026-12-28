import CoreImage
import Foundation

enum Lens {
    static let names = [
        String(localized: "原镜"),
        String(localized: "柔光"),
        String(localized: "鱼眼"),
        String(localized: "星芒"),
        String(localized: "移轴"),
        String(localized: "棱镜"),
        String(localized: "追焦")
    ]

    static func apply(_ image: CIImage, id: Int, amount: CGFloat) -> CIImage {
        let bounds = image.extent
        guard id > 0, amount > 0, !bounds.isEmpty, !bounds.isInfinite else { return image }
        let power = min(1, amount)
        let side = min(bounds.width, bounds.height)
        let center = CIVector(x: bounds.midX, y: bounds.midY)
        switch id {
        case 1:
            let haze = reducedPass(image) { small, edge in
                small.clampedToExtent().applyingFilter("CIGaussianBlur", parameters: [kCIInputRadiusKey: edge * 0.017])
            }
            let diffuse = mix(image, haze, fraction: power * 0.27)
            return screen(scaleRGB(haze, by: power * 0.26), over: diffuse)
        case 2:
            return image.applyingFilter("CIBumpDistortion", parameters: [
                kCIInputCenterKey: center, kCIInputRadiusKey: side * 0.78, kCIInputScaleKey: power * 0.68
            ]).cropped(to: bounds).applyingFilter("CIVignetteEffect", parameters: [
                kCIInputCenterKey: center, kCIInputRadiusKey: side * 0.52,
                kCIInputIntensityKey: power * 0.94, "inputFalloff": 0.52
            ]).cropped(to: bounds)
        case 3:
            let flare = reducedPass(image) { small, edge in starbursts(small, edge: edge) }
            return screen(scaleRGB(flare, by: 2.65 * power).applyingFilter("CIColorClamp"), over: image)
        case 4:
            let blur = reducedPass(image) { small, edge in
                small.clampedToExtent().applyingFilter("CIGaussianBlur", parameters: [kCIInputRadiusKey: edge * 0.023 * power])
            }
            guard let mask = tiltMask(bounds) else { return image }
            return masked(blur, over: image, mask: mask)
        case 5:
            return prism(image, power: power)
        case 6:
            let trails = reducedPass(image) { small, edge in
                let box = small.extent
                return small.clampedToExtent().applyingFilter("CIZoomBlur", parameters: [
                    kCIInputCenterKey: CIVector(x: box.midX, y: box.midY),
                    "inputAmount": edge * 0.082 * power
                ])
            }
            guard let mask = CIFilter(name: "CIRadialGradient", parameters: [
                kCIInputCenterKey: center, "inputRadius0": side * 0.12, "inputRadius1": side * 0.53,
                "inputColor0": gray(0), "inputColor1": gray(power)
            ])?.outputImage else { return image }
            return masked(trails, over: image, mask: mask.cropped(to: bounds))
        default:
            return image
        }
    }

    private static func reducedPass(_ image: CIImage, _ pass: (CIImage, CGFloat) -> CIImage) -> CIImage {
        let bounds = image.extent
        let longest = max(bounds.width, bounds.height)
        let ratio = min(1, 1024 / longest, max(0.5, 256 / longest))
        let down = CGAffineTransform(scaleX: ratio, y: ratio)
        let box = bounds.applying(down)
        let reduced = image.clampedToExtent().transformed(by: down).cropped(to: box)
        let effect = pass(reduced, min(box.width, box.height)).cropped(to: box)
        return effect.clampedToExtent().transformed(by: down.inverted()).cropped(to: bounds)
    }

    private static func starbursts(_ image: CIImage, edge: CGFloat) -> CIImage {
        let luma = CIVector(x: 0.51, y: 1.72, z: 0.17, w: 0)
        let bright = image.applyingFilter("CIColorMatrix", parameters: [
            "inputRVector": luma, "inputGVector": luma, "inputBVector": luma,
            "inputBiasVector": CIVector(x: -1.24, y: -1.24, z: -1.24, w: 0)
        ]).applyingFilter("CIColorClamp")
        let average = bright.clampedToExtent().applyingFilter("CIGaussianBlur", parameters: [kCIInputRadiusKey: edge * 0.018])
            .cropped(to: image.extent)
        let points = bright.applyingFilter("CIDifferenceBlendMode", parameters: [
            kCIInputBackgroundImageKey: average
        ]).applyingFilter("CIMultiplyBlendMode", parameters: [kCIInputBackgroundImageKey: bright])
        func ray(angle: CGFloat, radius: CGFloat) -> CIImage {
            points.applyingFilter("CIMotionBlur", parameters: [
                kCIInputAngleKey: angle, kCIInputRadiusKey: edge * radius
            ]).cropped(to: image.extent)
        }
        return screen(ray(angle: .pi / 6, radius: 0.095), over: ray(angle: 2 * .pi / 3, radius: 0.073))
    }

    private static func tiltMask(_ bounds: CGRect) -> CIImage? {
        let height = bounds.height
        func ramp(_ sign: CGFloat) -> CIImage? {
            let x = bounds.midX
            let y = bounds.midY - height * 0.035
            return CIFilter(name: "CISmoothLinearGradient", parameters: [
                "inputPoint0": CIVector(x: x, y: y + sign * height * 0.075),
                "inputPoint1": CIVector(x: x - sign * height * 0.035, y: y + sign * height * 0.37),
                "inputColor0": gray(0), "inputColor1": gray(1)
            ])?.outputImage?.cropped(to: bounds)
        }
        guard let upper = ramp(1), let lower = ramp(-1) else { return nil }
        return upper.applyingFilter("CIMaximumCompositing", parameters: [kCIInputBackgroundImageKey: lower])
    }

    private static func prism(_ image: CIImage, power: CGFloat) -> CIImage {
        let box = image.extent
        let zero = CIVector(x: 0, y: 0, z: 0, w: 0)
        func spectralBand(_ shift: CGFloat, removing first: String, and second: String) -> CIImage {
            let factor = 1 + shift * power
            let transform = CGAffineTransform(translationX: box.midX, y: box.midY)
                .scaledBy(x: factor, y: factor).translatedBy(x: -box.midX, y: -box.midY)
            return image.clampedToExtent().transformed(by: transform).cropped(to: box)
                .applyingFilter("CIColorMatrix", parameters: [first: zero, second: zero])
        }
        let red = spectralBand(0.074, removing: "inputGVector", and: "inputBVector")
        let blue = spectralBand(-0.057, removing: "inputRVector", and: "inputGVector")
        let green = image.applyingFilter("CIColorMatrix", parameters: ["inputRVector": zero, "inputBVector": zero])
        return mix(image, screen(red, over: screen(blue, over: green)), fraction: power * 0.74)
    }

    private static func scaleRGB(_ image: CIImage, by gain: CGFloat) -> CIImage {
        image.applyingFilter("CIColorMatrix", parameters: [
            "inputRVector": CIVector(x: gain, y: 0, z: 0, w: 0),
            "inputGVector": CIVector(x: 0, y: gain, z: 0, w: 0),
            "inputBVector": CIVector(x: 0, y: 0, z: gain, w: 0)
        ])
    }

    private static func gray(_ level: CGFloat) -> CIColor {
        CIColor(red: level, green: level, blue: level, alpha: 1)
    }

    private static func screen(_ top: CIImage, over base: CIImage) -> CIImage {
        top.applyingFilter("CIScreenBlendMode", parameters: [kCIInputBackgroundImageKey: base])
            .cropped(to: base.extent)
    }

    private static func masked(_ top: CIImage, over base: CIImage, mask: CIImage) -> CIImage {
        top.applyingFilter("CIBlendWithMask", parameters: [
            kCIInputBackgroundImageKey: base, "inputMaskImage": mask
        ]).cropped(to: base.extent)
    }

    private static func mix(_ image: CIImage, _ target: CIImage, fraction: CGFloat) -> CIImage {
        image.applyingFilter("CIDissolveTransition", parameters: [
            kCIInputTargetImageKey: target, kCIInputTimeKey: fraction
        ]).cropped(to: image.extent)
    }
}
