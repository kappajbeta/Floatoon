import SwiftUI

@main
struct FloatoonApp: App {
    var body: some Scene {
        WindowGroup { LaunchView() }
    }
}

private struct LaunchView: View {
    @Environment(\.colorScheme) private var scheme
    @State private var launching = true
    @State private var fading = false

    var body: some View {
        ZStack {
            Color(uiColor: FloatoonArt.sky(scheme == .dark)).ignoresSafeArea()
            if launching {
                FloatoonSplash()
                    .compositingGroup()
                    .opacity(fading ? 0 : 1)
                    .animation(.easeInOut(duration: 1.0), value: fading)
                    .task {
                        do {
                            try await Task.sleep(for: .seconds(3.83))
                            fading = true
                            try await Task.sleep(for: .seconds(1.05))
                            launching = false
                        } catch { return }
                    }
            } else {
                ContentView()
            }
        }
    }
}

private struct FloatoonSplash: View {
    @Environment(\.colorScheme) private var scheme
    private var ink: Color { Color(uiColor: FloatoonArt.ink(scheme == .dark)) }
    @State private var lettersVisible = false
    @State private var landed = false
    @State private var balloonsVisible = false

    var body: some View {
        GeometryReader { proxy in
            let size = proxy.size
            let em = min(size.width / 5.55, size.height / 2.8, 135)
            let travel = size.height * 0.24
            HStack(alignment: .center, spacing: em * 0.022) {
                Text("Float").opacity(lettersVisible ? 1 : 0)
                balloon(em, from: -travel, tilt: -9, isRight: false)
                balloon(em, from: travel, tilt: 9, isRight: true)
                Text("n").opacity(lettersVisible ? 1 : 0)
            }
            .fixedSize()
            .font(.system(size: em, weight: .semibold, design: .rounded))
            .foregroundStyle(ink)
            .position(x: size.width / 2, y: size.height / 2)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Floatoon")
        }
        .ignoresSafeArea()
        .background(Color(uiColor: FloatoonArt.sky(scheme == .dark)).ignoresSafeArea())
        .onAppear {
            withAnimation(.easeIn(duration: 0.53)) { lettersVisible = true }
            withAnimation(.easeIn(duration: 0.18).delay(0.62)) { balloonsVisible = true }
            withAnimation(.spring(duration: 2.36, bounce: 0.18).delay(0.62)) { landed = true }
        }
    }

    private func balloon(_ em: CGFloat, from offset: CGFloat, tilt: Double, isRight: Bool) -> some View {
        Canvas { context, size in
            // Draw in a 56 × 90 box. The string extends below the type baseline.
            context.scaleBy(x: size.width / 56, y: size.height / 90)
            var thread = Path()
            thread.move(to: CGPoint(x: 28, y: 64))
            thread.addCurve(to: CGPoint(x: 27, y: 88),
                            control1: CGPoint(x: 20, y: 72), control2: CGPoint(x: 36, y: 80))
            context.stroke(thread, with: .color(ink.opacity(0.76)),
                           style: StrokeStyle(lineWidth: 1.45, lineCap: .round))
            let fill = isRight ? Color(uiColor: FloatoonArt.ui(0xEF8A37)) : .floatoonGreen
            var knot = Path()
            knot.move(to: CGPoint(x: 28, y: 57))
            knot.addLine(to: CGPoint(x: 23, y: 65))
            knot.addLine(to: CGPoint(x: 33, y: 65))
            knot.closeSubpath()
            context.fill(knot, with: .color(fill))
            var body = Path()
            body.move(to: CGPoint(x: 28, y: 60))
            body.addCurve(to: CGPoint(x: 1, y: 27), control1: CGPoint(x: 13, y: 59), control2: CGPoint(x: 1, y: 42))
            body.addCurve(to: CGPoint(x: 55, y: 27), control1: CGPoint(x: 1, y: -8), control2: CGPoint(x: 55, y: -8))
            body.addCurve(to: CGPoint(x: 28, y: 60), control1: CGPoint(x: 55, y: 42), control2: CGPoint(x: 43, y: 59))
            context.fill(body, with: .color(fill))
            var highlight = Path()
            highlight.move(to: CGPoint(x: 19, y: 12))
            highlight.addQuadCurve(to: CGPoint(x: 11, y: 38), control: CGPoint(x: 12, y: 24))
            highlight.addQuadCurve(to: CGPoint(x: 19, y: 12), control: CGPoint(x: 5, y: 21))
            highlight.closeSubpath()
            context.fill(highlight, with: .color(.white.opacity(0.23)))
        }
        .frame(width: em * 0.56, height: em * 0.90)
        .opacity(balloonsVisible ? 1 : 0)
        .rotationEffect(.degrees(landed ? 0 : tilt))
        .offset(y: em * 0.235 + (landed ? em * (isRight ? -0.16 : 0.075) : offset))
    }
}


extension Color {
    static let floatoonGreen = Color(.sRGB, red: 0x74 / 255.0, green: 0xEB / 255.0, blue: 0x34 / 255.0)
}
