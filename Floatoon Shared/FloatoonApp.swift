import SwiftUI

@main
struct FloatoonApp: App {
    var body: some Scene {
        WindowGroup { LaunchView() }
    }
}

private struct LaunchView: View {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.scenePhase) private var phase
    @AppStorage("Floatoon.weatherIntro") private var completed = false
    @AppStorage("Floatoon.musicEnabled") private var music = true
    @AppStorage(GameAppearance.key) private var appearance = GameAppearance.system
    @StateObject private var sky = LocalSky()
    @State private var launching = true
    @State private var fading = false
    @State private var pageTwo = false
    @State private var arrow = false
    @State private var waiting = false

    private func advance() {
        guard !pageTwo else {
            waiting = true
            sky.setEnabled(true)
            if !sky.asking { completed = true }
            return
        }
        withAnimation(.easeInOut(duration: 0.4)) { pageTwo = true }
    }

    private func titleMusic() {
        if launching { MainScene.titleMusic(music && phase == .active) }
    }

    var body: some View {
        let theme = sky.enabled ? (sky.scheme ?? scheme) : appearance.resolve(scheme)
        ZStack {
            Color(uiColor: FloatoonArt.sky(theme == .dark)).ignoresSafeArea()
            if launching {
                ZStack(alignment: .bottom) {
                    if pageTwo {
                        VStack(spacing: 20) {
                            Image(systemName: "cloud.sun.bolt.fill").font(.system(size: 64))
                            Text("Play in your weather").font(.title.bold())
                            Text("Let sunrise and sunset change the sky. Float through local rain or snow, and dodge flashing storm clouds before they pop your balloon.")
                            Text("With your permission, this is extra dimension can be added to the gameplay to make it more fun. You can turn Local Weather off anytime in Settings.")
                                .font(.subheadline)
                        }
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: 400)
                        .padding(.horizontal, 28)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .padding(.bottom, 85)
                    } else {
                        FloatoonSplash()
                    }
                    if arrow && !completed {
                        VStack(spacing: 12) {
                            Button(action: advance) {
                                Image(systemName: "arrow.right").font(.title2.bold())
                                    .frame(width: 58, height: 58)
                                    .background(Color(uiColor: FloatoonArt.cloud(theme == .dark)), in: Circle())
                            }
                            .accessibilityLabel(pageTwo ? "Next, request location access" : "Next")
                            if pageTwo {
                                Button("Not now") { sky.setEnabled(false); completed = true }
                                    .frame(minHeight: 44)
                            }
                        }.disabled(waiting).padding(.bottom, 22)
                    }
                }
                .fontDesign(.rounded)
                .foregroundStyle(Color(uiColor: FloatoonArt.ink(theme == .dark)))
                .compositingGroup()
                .opacity(fading ? 0 : 1)
                .animation(.easeInOut(duration: 1), value: fading)
                .task {
                    let returning = completed
                    do {
                        try await Task.sleep(for: .seconds(returning ? 3.83 : 2.9))
                        if returning { fading = true }
                        else { withAnimation { arrow = true } }
                    } catch {}
                }
                .onChange(of: completed) { _, done in if done { fading = true } }
                .onChange(of: sky.asking) { _, asking in
                    if waiting && !asking { completed = true }
                }
                .task(id: fading) {
                    guard fading else { return }
                    do {
                        try await Task.sleep(for: .seconds(1.05))
                        launching = false
                    } catch {}
                }
            } else {
                ContentView()
            }
        }
        .environmentObject(sky)
        .environment(\.colorScheme, theme)
        .onChange(of: phase, initial: true) { _, value in
            sky.sceneChanged(value)
            titleMusic()
        }
        .task {
            while !Task.isCancelled {
                do { try await Task.sleep(for: .seconds(30)) } catch { return }
                sky.applyForecast() // Daylight and hourly storm changes use the cached response.
            }
        }
    }
}

private struct FloatoonSplash: View {
    @Environment(\.colorScheme) private var scheme
    private var ink: Color { Color(uiColor: FloatoonArt.ink(scheme == .dark)) }
    @State private var lettersVisible = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var bob = false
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
            if !reduceMotion {
                withAnimation(.easeInOut(duration: 1.65).repeatForever(autoreverses: true).delay(2.6)) { bob = true }
            }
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
        .offset(y: bob ? em * (isRight ? -0.055 : 0.055) : 0)
        .rotationEffect(.degrees(landed ? 0 : tilt))
        .offset(y: em * 0.235 + (landed ? em * (isRight ? -0.16 : 0.075) : offset))
    }
}


extension Color {
    static let floatoonGreen = Color(.sRGB, red: 0x74 / 255.0, green: 0xEB / 255.0, blue: 0x34 / 255.0)
}
