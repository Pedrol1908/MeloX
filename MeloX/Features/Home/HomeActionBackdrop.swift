import SwiftUI

/// Only the artwork ticks. The button, title and playback action stay outside the timeline.
struct HomeActionBackdrop: View {
    let action: HomeQuickAction
    let allowsMotion: Bool

    @Environment(\.colorSchemeContrast) private var contrast
    @State private var visible = false
    @State private var resumedAt: Date?
    @State private var elapsed: TimeInterval = 0

    var body: some View {
        LinearGradient(colors: action.colors, startPoint: .topLeading, endPoint: .bottomTrailing)
            .overlay {
                artwork
                    .onScrollVisibilityChange(threshold: 0.01) { visible = $0 }
                    .onChange(of: allowsMotion && visible, initial: true) { _, active in
                        setRunning(active)
                    }
                    .onDisappear { setRunning(false) }
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }

    private func setRunning(_ active: Bool) {
        let now = Date.now
        if let resumedAt { elapsed += max(0, now.timeIntervalSince(resumedAt)) }
        resumedAt = active ? now : nil
    }

    private var artwork: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: resumedAt == nil)) { timeline in
            let seconds = elapsed + (resumedAt.map { max(0, timeline.date.timeIntervalSince($0)) } ?? 0)
            Canvas { context, size in
                guard size.width > 0, size.height > 0 else { return }
                let frame = HomeArtworkFrame(size: size)
                switch action {
                case .dailySongs:
                    frame.ribbons(in: &context, phase: CGFloat(seconds) * .pi / 6)
                case .privateRadar:
                    frame.waves(in: &context, time: CGFloat(seconds))
                case .privateRoaming:
                    frame.fan(in: &context, phase: CGFloat(seconds) * .pi / 8)
                case .hotSongs:
                    frame.flames(in: &context, time: CGFloat(seconds))
                case .heartMode:
                    frame.breath(in: &context, phase: CGFloat(seconds) * .pi / 3)
                case .similarSongs:
                    frame.harmonics(in: &context, phase: CGFloat(seconds) * .pi / 5)
                }
            }
        }
        // Preserve the bright upper-right detail and protect the white text at bottom left.
        .overlay {
            LinearGradient(
                colors: [.clear, .black.opacity(0.16), .black.opacity(contrast == .increased ? 0.70 : 0.56)],
                startPoint: UnitPoint(x: 0.64, y: 0.02),
                endPoint: UnitPoint(x: 0.44, y: 0.96)
            )
        }
    }
}

private struct HomeArtworkFrame {
    let size: CGSize

    private func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
        CGPoint(x: x * size.width, y: y * size.height)
    }

    func ribbons(in context: inout GraphicsContext, phase: CGFloat) {
        let glow = point(0.7 + 0.19 * cos(phase), 0.24 + 0.2 * sin(phase))
        context.fill(Path(CGRect(origin: .zero, size: size)), with: .radialGradient(
            Gradient(colors: [Color(red: 1, green: 0.84, blue: 0.60), .orange.opacity(0.72), .clear]),
            center: glow, startRadius: 0, endRadius: size.width * 0.64
        ))
        // Alternating bends make the folds cross and reveal the warm light behind them.
        for index in 0..<4 {
            let offset = CGFloat(index) * 0.13
            let angle = phase + CGFloat(index) * 1.45
            let crest = 0.04 + offset + 0.26 * sin(angle)
            var edge = Path()
            edge.move(to: point(-0.1, 0.34 + offset))
            edge.addCurve(
                to: point(1.1, crest),
                control1: point(0.30 + 0.12 * cos(angle), 1.2 - offset),
                control2: point(0.72, crest - 0.36 * cos(angle))
            )
            var fold = edge
            fold.addLine(to: point(1.1, 1.1))
            fold.addLine(to: point(-0.1, 1.1))
            fold.closeSubpath()
            context.fill(fold, with: .linearGradient(
                Gradient(colors: [.white.opacity(0.34), .pink.opacity(0.72), Color(red: 0.60, green: 0, blue: 0.25)]),
                startPoint: point(0.86, crest - 0.12), endPoint: point(0.47, 1.12)
            ))
            context.stroke(edge, with: .color(.white.opacity(0.22)), lineWidth: 1)
        }
    }

    func waves(in context: inout GraphicsContext, time: CGFloat) {
        let center = point(0.79, 0.24)
        context.fill(Path(CGRect(origin: .zero, size: size)), with: .radialGradient(
            Gradient(colors: [.white.opacity(0.94), .cyan.opacity(0.78), .indigo.opacity(0.60), .clear]),
            center: center, startRadius: 0, endRadius: size.width * (0.56 + 0.07 * cos(time))
        ))
        let spacing = size.width * 0.16
        let sweep = (time / 2).truncatingRemainder(dividingBy: 1)
        for index in 0..<7 {
            let step = CGFloat(index) + sweep
            let radius = spacing * step
            let strength = Double(sin(.pi * step / 7))
            let ring = Path(ellipseIn: CGRect(
                x: center.x - radius, y: center.y - radius, width: 2 * radius, height: 2 * radius
            ))
            context.stroke(ring, with: .linearGradient(
                Gradient(colors: [.purple.opacity(0.34 * strength), .white.opacity(0.32 * strength)]),
                startPoint: point(0.18, 0.06), endPoint: point(0.91, 0.92)
            ), lineWidth: spacing * 0.72)
            context.stroke(ring, with: .color(.white.opacity(0.44 * strength)), lineWidth: 1.2)
        }
    }

    func flames(in context: inout GraphicsContext, time: CGFloat) {
        let warmth = Gradient(colors: [.yellow.opacity(0.82), .orange, .red.opacity(0.15)])
        for index in 0..<7 {
            let step = CGFloat(index)
            let angle = time * 1.4 + step * 2.4
            let x = step * 0.18 - 0.08
            let reach = 0.26 + 0.2 * cos(angle)
            let tip = point(x + 0.17 + 0.07 * sin(angle), reach)
            var flame = Path()
            flame.move(to: point(x - 0.18, 1.05))
            flame.addCurve(to: tip, control1: point(x - 0.04, 0.62), control2: point(x + 0.24, 0.65))
            flame.addCurve(to: point(x + 0.24, 1.05), control1: point(x + 0.19, 0.65),
                           control2: point(x + 0.02, 0.70))
            flame.closeSubpath()
            context.fill(flame, with: .linearGradient(warmth, startPoint: tip, endPoint: point(x, 1)))
            let rise = (time / 3.8 + step * 0.39).truncatingRemainder(dividingBy: 1)
            let ember = point(x + 0.12 * rise, 0.92 - rise)
            let spark = Path(ellipseIn: CGRect(x: ember.x, y: ember.y, width: 2, height: 5))
            context.fill(spark, with: .color(.white.opacity(0.65 * Double(sin(.pi * rise)))))
        }
    }

    func breath(in context: inout GraphicsContext, phase: CGFloat) {
        let area = Path(CGRect(origin: .zero, size: size))
        let pulse = 0.5 + 0.5 * sin(phase)
        let focus = point(0.72 + 0.06 * cos(phase), 0.37 + 0.05 * sin(phase))
        context.fill(area, with: .radialGradient(
            Gradient(colors: [.indigo, .purple.opacity(0.7), .clear]),
            center: point(0.14, 0.74), startRadius: 0, endRadius: size.width * (0.90 - pulse * 0.22)
        ))
        let radius = size.height * (0.53 + 0.31 * pulse)
        context.fill(area, with: .radialGradient(
            Gradient(colors: [.pink, .pink.opacity(0.77), .white.opacity(0.62), .pink.opacity(0.38), .clear]),
            center: focus, startRadius: 0, endRadius: radius
        ))
        context.fill(area, with: .radialGradient(
            Gradient(colors: [.white.opacity(0.55), .clear]),
            center: point(0.61 + 0.17 * pulse, 0.21), startRadius: 0, endRadius: radius * 0.68
        ))
    }

    func harmonics(in context: inout GraphicsContext, phase: CGFloat) {
        let tint = Gradient(colors: [.indigo.opacity(0.58), .cyan.opacity(0.26), .clear])
        context.fill(Path(CGRect(origin: .zero, size: size)), with: .linearGradient(
            tint, startPoint: point(0.1, 0.85), endPoint: point(0.87, 0.09)
        ))
        for strand in 0..<10 {
            let upper = strand < 5
            let offset = CGFloat(strand % 5) * 0.055
            let swing = 0.22 * sin(phase + offset * 6)
            let y = upper ? 0.22 + offset : 0.81 - offset
            let excursion: CGFloat = upper ? 0.64 : -0.64
            var line = Path()
            line.move(to: point(-0.08, y + swing))
            line.addCurve(to: point(0.54, 0.5 - swing),
                          control1: point(0.16, y + excursion), control2: point(0.33, y + swing))
            line.addCurve(to: point(1.08, 1 - y - swing),
                          control1: point(0.75, 1 - y - 3 * swing), control2: point(0.82, y - excursion))
            let ink = Gradient(colors: [.white.opacity(0.08), .white.opacity(0.65), .mint.opacity(0.75)])
            context.stroke(line, with: .linearGradient(ink, startPoint: point(0, 0.6), endPoint: point(1, 0.5)),
                           lineWidth: strand % 5 == 0 ? 3 : 1.2)
        }
    }

    func fan(in context: inout GraphicsContext, phase: CGFloat) {
        let pivot = point(0.89 + 0.08 * sin(phase), 1.15)
        let reach = max(size.width, size.height) * 2
        let colors = Gradient(colors: [.indigo, .blue.opacity(0.74), .cyan, .mint.opacity(0.8)])
        let light = point(0.72 + 0.2 * cos(phase), -0.25)
        context.fill(Path(CGRect(origin: .zero, size: size)), with: .linearGradient(
            colors, startPoint: point(0.32, 1.15), endPoint: light
        ))
        for index in 0..<14 {
            let spread = CGFloat(index) * 0.19
            let angle = spread - 0.26 + 0.15 * sin(phase + spread)
            let dx = -cos(angle)
            let dy = -sin(angle)
            let tip = CGPoint(x: pivot.x + dx * reach, y: pivot.y + dy * reach)
            let middle = CGPoint(x: pivot.x + dx * reach * 0.43, y: pivot.y + dy * reach * 0.43)
            let twist = 0.10 + 0.035 * cos(phase)
            let fold = CGPoint(x: middle.x - dy * reach * twist, y: middle.y + dx * reach * twist)
            var blade = Path()
            blade.move(to: pivot)
            blade.addQuadCurve(to: tip, control: fold)
            blade.addLine(to: pivot)
            blade.closeSubpath()
            context.fill(blade, with: .linearGradient(
                Gradient(colors: [.white.opacity(0.38), .indigo.opacity(0.14)]),
                startPoint: middle, endPoint: fold
            ))
        }
    }
}
