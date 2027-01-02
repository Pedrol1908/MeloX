import Foundation

/// Album and playlist ink in encoded sRGB. Reuses the cover's nine samples
/// before the animated player applies its own saturation and value adjustments.
/// Share these immutable, SIMD-heavy values instead of copying them through
/// every artwork task, including the mini player's one-color lookup.
nonisolated final class ArtworkCollectionPalette: Equatable, Sendable {
    typealias RGB = SIMD3<Double>

    let prefersDarkAppearance: Bool
    let backgroundRGB: RGB
    let primaryRGB: RGB
    let secondaryRGB: RGB
    let iconRGB: RGB
    static let blurOpacity = 0.075

    static func == (lhs: ArtworkCollectionPalette, rhs: ArtworkCollectionPalette) -> Bool {
        lhs === rhs || (lhs.prefersDarkAppearance == rhs.prefersDarkAppearance
            && lhs.backgroundRGB == rhs.backgroundRGB && lhs.primaryRGB == rhs.primaryRGB
            && lhs.secondaryRGB == rhs.secondaryRGB && lhs.iconRGB == rhs.iconRGB)
    }

    init(samples: [RGB]) {
        let tone = Self.dominantTone(samples)
        let white = RGB(repeating: 1)
        let black = RGB.zero
        let base = Self.sRGB(tone)
        let dark = abs(Self.contrast(white, on: base)) >= abs(Self.contrast(black, on: base))

        // Leave room for labels and artwork texture even on high-chroma covers.
        let lightness = dark ? 0.215 + 0.24 * tone.x : 0.835 + 0.12 * tone.x
        let chroma = hypot(tone.y, tone.z)
        let scale = min(0.95, (dark ? 0.145 : 0.095) / max(chroma, 0.001))
        let background = Self.sRGB(RGB(lightness, tone.y * scale, tone.z * scale))
        let ink = dark ? white : black
        let worstCase = background + (ink - background) * Self.blurOpacity

        func label(_ lightness: Double, contrast: Double) -> RGB {
            let tint = Self.sRGB(RGB(lightness, tone.y * 0.17, tone.z * 0.17))
            for step in 0...8 {
                let color = tint + (ink - tint) * (Double(step) / 8)
                if abs(Self.contrast(color, on: worstCase)) >= contrast { return color }
            }
            return ink
        }

        prefersDarkAppearance = dark
        backgroundRGB = background
        primaryRGB = ink
        secondaryRGB = label(dark ? 0.86 : 0.36, contrast: 62)
        iconRGB = label(dark ? 0.81 : 0.43, contrast: 50)
    }

    // The densest neighborhood in OKLab retains the dominant hue even if a
    // contrasting logo or border would wash out a single whole-cover average.
    private static func dominantTone(_ samples: [RGB]) -> RGB {
        let tones = samples.compactMap { sample -> RGB? in
            guard sample.x.isFinite, sample.y.isFinite, sample.z.isFinite else { return nil }
            return oklab(sample)
        }
        var best = RGB(0.4, 0, 0)
        var bestWeight = 0.0
        for center in tones {
            var sum = RGB.zero
            var weight = 0.0
            for tone in tones {
                let d = tone - center
                let distanceSquared = d.x * d.x + d.y * d.y + d.z * d.z
                let strength = max(0, 1 - distanceSquared / 0.0256)
                sum += tone * strength
                weight += strength
            }
            if weight > bestWeight {
                bestWeight = weight
                best = sum / weight
            }
        }
        return best
    }

    // Signed APCA Lc (0.0.98G). Inputs are encoded sRGB rather than linear RGB.
    static func contrast(_ text: RGB, on surface: RGB) -> Double {
        func luminance(_ rgb: RGB) -> Double {
            let y = 0.2126729 * pow(rgb.x, 2.4) + 0.7151522 * pow(rgb.y, 2.4) + 0.0721750 * pow(rgb.z, 2.4)
            return y + pow(max(0, 0.022 - y), 1.414)
        }
        let foreground = luminance(text)
        let background = luminance(surface)
        let lightText = foreground > background
        let raw = lightText
            ? pow(background, 0.65) - pow(foreground, 0.62)
            : pow(background, 0.56) - pow(foreground, 0.57)
        let scaled = raw * 1.14
        guard abs(scaled) >= 0.1 else { return 0 }
        return 100 * (scaled + (lightText ? 0.027 : -0.027))
    }

    // Standard OKLab transforms (Björn Ottosson, https://bottosson.github.io/posts/oklab/).
    private static func oklab(_ rgb: RGB) -> RGB {
        func linear(_ value: Double) -> Double {
            let v = min(1, max(0, value))
            return v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4)
        }
        let r = linear(rgb.x), g = linear(rgb.y), b = linear(rgb.z)
        let l = cbrt(0.4122214708 * r + 0.5363325363 * g + 0.0514459929 * b)
        let m = cbrt(0.2119034982 * r + 0.6806995451 * g + 0.1073969566 * b)
        let s = cbrt(0.0883024619 * r + 0.2817188376 * g + 0.6299787005 * b)
        return RGB(
            0.2104542553 * l + 0.7936177850 * m - 0.0040720468 * s,
            1.9779984951 * l - 2.4285922050 * m + 0.4505937099 * s,
            0.0259040371 * l + 0.7827717662 * m - 0.8086757660 * s
        )
    }

    private static func sRGB(_ tone: RGB) -> RGB {
        func cube(_ x: Double) -> Double { x * x * x }
        func encode(_ linear: Double) -> Double {
            let v = min(1, max(0, linear))
            return v <= 0.0031308 ? v * 12.92 : 1.055 * pow(v, 1 / 2.4) - 0.055
        }
        // Contract out-of-gamut chroma without changing lightness or hue.
        var a = tone.y, b = tone.z
        for _ in 0..<16 {
            let l = cube(tone.x + 0.3963377774 * a + 0.2158037573 * b)
            let m = cube(tone.x - 0.1055613458 * a - 0.0638541728 * b)
            let s = cube(tone.x - 0.0894841775 * a - 1.2914855480 * b)
            let red = 4.0767416621 * l - 3.3077115913 * m + 0.2309699292 * s
            let green = -1.2684380046 * l + 2.6097574011 * m - 0.3413193965 * s
            let blue = -0.0041960863 * l - 0.7034186147 * m + 1.7076147010 * s
            if min(red, green, blue) >= -0.00001 && max(red, green, blue) <= 1.00001 {
                return RGB(encode(red), encode(green), encode(blue))
            }
            a *= 0.82
            b *= 0.82
        }
        return RGB(repeating: encode(cube(tone.x)))
    }
}
