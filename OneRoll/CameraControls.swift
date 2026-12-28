import AVFoundation
import SwiftUI

private let amberLight = Color(red: 1, green: 0.54, blue: 0.19)

struct CameraMeter: View {
    @Binding var ev: Double

    private var readout: String { String(format: "%+.1f", ev) }

    var body: some View {
        HStack(spacing: 12) {
            Button { ev = 0 } label: {
                VStack(alignment: .leading, spacing: 0) {
                    Text(verbatim: "EV").font(.system(size: 10, weight: .bold, design: .monospaced))
                    Text(verbatim: readout).font(.system(.headline, design: .monospaced))
                        .lineLimit(1).minimumScaleFactor(0.52)
                }
                .frame(width: 51, height: 44)
                .foregroundStyle(amberLight)
            }
            .accessibilityLabel(Text("重置曝光"))
            GeometryReader { proxy in
                let length = max(1, proxy.size.width - 24)
                let x = 12 + CGFloat(ev + 2) * length / 4
                ZStack(alignment: .topLeading) {
                    ForEach(0..<25, id: \.self) { tick in
                        let major = tick % 6 == 0
                        let position = 12 + CGFloat(tick) * length / 24
                        Rectangle()
                            .fill(major ? Color.white.opacity(0.72) : Color.white.opacity(0.34))
                            .frame(width: major ? 1.5 : 1, height: major ? 12 : 6)
                            .position(x: position, y: 14)
                        if major {
                            Text(verbatim: ["−2", "−1", "0", "+1", "+2"][tick / 6])
                                .font(.system(size: 11, weight: .medium, design: .monospaced))
                                .foregroundStyle(.white.opacity(0.83))
                                .position(x: position, y: 32)
                        }
                    }
                    Capsule()
                        .fill(amberLight)
                        .frame(width: 4, height: 20)
                        .shadow(color: amberLight.opacity(0.55), radius: 4)
                        .position(x: x, y: 14)
                }
                .frame(width: proxy.size.width, height: 44)
                .contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 0).onChanged { drag in
                    let value = Double((drag.location.x - 12) / length) * 4 - 2
                    ev = min(2, max(-2, (value * 10).rounded() / 10))
                })
            }
            .frame(height: 44)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text("曝光补偿"))
            .accessibilityValue(Text(verbatim: "\(readout) EV"))
            .accessibilityAdjustableAction { direction in
                switch direction {
                case .increment: ev = min(2, (ev * 10 + 1).rounded() / 10)
                case .decrement: ev = max(-2, (ev * 10 - 1).rounded() / 10)
                @unknown default: break
                }
            }
            .sensoryFeedback(.selection, trigger: Int(ev.rounded()))
        }
    }
}

struct CameraShutter: View {
    let turn: Double
    let busy: Bool

    var body: some View {
        ArtObject("Shutter")
            .rotationEffect(.degrees(turn))
            .shadow(color: .black.opacity(0.74), radius: busy ? 1 : 4, y: busy ? 1 : 4)
            .scaleEffect(busy ? 0.94 : 1)
            .animation(.easeOut(duration: 0.12), value: busy)
            .contentShape(Circle())
    }
}

struct FrameCounter: View {
    let remaining: Int
    let capacity: Int

    var body: some View {
        GeometryReader { proxy in
            let side = min(proxy.size.width, proxy.size.height)
            HStack(alignment: .firstTextBaseline, spacing: 0) {
                Text(verbatim: "\(remaining)")
                    .font(.system(size: side * 0.22, weight: .medium))
                    .contentTransition(.numericText(value: Double(remaining)))
                Text(verbatim: "/\(capacity)")
                    .font(.system(size: side * 0.171, weight: .medium))
            }
            .monospacedDigit().lineLimit(1).minimumScaleFactor(0.8)
            .foregroundStyle(Color.ink)
            .frame(width: side * 0.61, height: side * 0.4)
            .position(x: proxy.size.width / 2, y: proxy.size.height / 2)
        }
        .contentShape(Circle())
    }
}

final class FilmWinder {
    private lazy var player: AVAudioPlayer? = {
        try? AVAudioSession.sharedInstance().setCategory(.ambient)
        let rate = 22_050
        let frames = rate / 4
        var wav = Data()
        func append<T: FixedWidthInteger>(_ value: T) {
            var little = value.littleEndian
            withUnsafeBytes(of: &little) { wav.append(contentsOf: $0) }
        }
        wav.append(contentsOf: "RIFF".utf8)
        append(UInt32(36 + frames * 2))
        wav.append(contentsOf: "WAVEfmt ".utf8)
        append(UInt32(16))
        append(UInt16(1))
        append(UInt16(1))
        append(UInt32(rate))
        append(UInt32(rate * 2))
        append(UInt16(2))
        append(UInt16(16))
        wav.append(contentsOf: "data".utf8)
        append(UInt32(frames * 2))
        for i in 0..<frames {
            let t = Double(i) / Double(rate)
            var sample = 0.0
            for click in 0...6 {
                let dt = t - Double(click) * 0.033
                guard dt >= 0 && dt < 0.033 else { continue }
                let pitch = click == 0 ? 410.0 : 980.0 + 55 * Double(click)
                let noise = Double.random(in: -0.65...0.65)
                let wave = sin(2 * Double.pi * dt * pitch) * 0.35 + noise
                sample = wave * exp(-dt * 165) * (click == 0 ? 0.64 : 0.24)
            }
            append(Int16(sample * 32_000))
        }
        return try? AVAudioPlayer(data: wav)
    }()

    func play() {
        player?.currentTime = 0
        player?.play()
    }
}
