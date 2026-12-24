import SwiftUI
import Combine
import GameKit
import SpriteKit

struct GameplayNotice: Hashable {
    enum Kind { case prompt, frenzy, mode, reward, activity, unlock }
    let kind: Kind
    let title: String
    let symbol: String
    let value: String?

    init(_ kind: Kind, _ title: String, _ symbol: String, _ value: String? = nil) {
        self.kind = kind
        self.title = title
        self.symbol = symbol
        self.value = value
    }

    static let homingIcon = "floatoon.homingRocket"
    static let frenzy = Self(.frenzy, "Frenzy!", "bolt.fill", "2× points")
    static let perfect = Self(.reward, "Perfect encounter", "trophy.fill", "+200")
    static let breather = Self(.mode, "Breather", "wind", "Half points")

    static func nearMiss(_ multiplier: Int, points: Int?) -> Self {
        let title = multiplier > 1 ? "Near miss!  \(multiplier)×" : "Near miss!"
        return Self(.activity, title, multiplier > 1 ? "flame.fill" : "scope",
                    points.map { "+\($0)" })
    }
}

private struct HomingRocketIcon: View {
    var body: some View {
        ZStack {
            Path { path in
                path.move(to: CGPoint(x: 13.2, y: 10.8))
                path.addQuadCurve(to: CGPoint(x: 5.7, y: 14.2), control: CGPoint(x: 9, y: 10.6))
                path.addLine(to: CGPoint(x: 2.9, y: 14.1))
                path.addLine(to: CGPoint(x: 0.9, y: 16.5))
                path.addLine(to: CGPoint(x: 4.2, y: 16.8))
                path.addLine(to: CGPoint(x: 7.2, y: 19.8))
                path.addLine(to: CGPoint(x: 7.5, y: 23.1))
                path.addLine(to: CGPoint(x: 9.9, y: 21.1))
                path.addLine(to: CGPoint(x: 9.8, y: 18.3))
                path.addQuadCurve(to: CGPoint(x: 13.2, y: 10.8), control: CGPoint(x: 13.4, y: 15))
                path.closeSubpath()
                path.addEllipse(in: CGRect(x: 8, y: 13.4, width: 2.6, height: 2.6))
                path.move(to: CGPoint(x: 4.1, y: 18.1))
                path.addLine(to: CGPoint(x: 1.5, y: 22.5))
                path.addLine(to: CGPoint(x: 5.9, y: 19.9))
                path.closeSubpath()
            }
            .fill(style: FillStyle(eoFill: true))
            Path { path in
                path.addEllipse(in: CGRect(x: 13.7, y: 2.7, width: 7.6, height: 7.6))
                for sign: CGFloat in [-1, 1] {
                    path.move(to: CGPoint(x: 17.5 + sign * 2.2, y: 6.5))
                    path.addLine(to: CGPoint(x: 17.5 + sign * 5.4, y: 6.5))
                    path.move(to: CGPoint(x: 17.5, y: 6.5 + sign * 2.2))
                    path.addLine(to: CGPoint(x: 17.5, y: 6.5 + sign * 5.4))
                }
            }
            .stroke(style: StrokeStyle(lineWidth: 1.5, lineCap: .round))
        }
        .frame(width: 24, height: 24)
    }
}

enum FloatoonArt {
    static func ui(_ hex: UInt32) -> UIColor {
        UIColor(red: CGFloat((hex >> 16) & 255) / 255,
                green: CGFloat((hex >> 8) & 255) / 255,
                blue: CGFloat(hex & 255) / 255, alpha: 1)
    }

    static func sky(_ dark: Bool) -> UIColor { ui(dark ? 0x162538 : 0xCBE8F1) }
    static func cloud(_ dark: Bool) -> UIColor { ui(dark ? 0x30435A : 0xF2F3E9) }
    static func ink(_ dark: Bool) -> UIColor { ui(dark ? 0xF3EFE7 : 0x202D51) }
    static func surface(_ dark: Bool) -> UIColor { ui(dark ? 0x344860 : 0xFFF9E9) }
    static func indigo(_ dark: Bool) -> UIColor { ui(dark ? 0x858BE4 : 0x384582) }
    static func coral(_ dark: Bool) -> UIColor { ui(dark ? 0xFA7768 : 0xD85745) }
}

private enum HUD {
    static func surface(_ scheme: ColorScheme) -> Color {
        Color(uiColor: FloatoonArt.surface(scheme == .dark))
    }

    static func ink(_ scheme: ColorScheme) -> Color {
        Color(uiColor: FloatoonArt.ink(scheme == .dark))
    }

    static func capsule(_ scheme: ColorScheme, strongBorder: Bool = false) -> some View {
        Capsule().fill(surface(scheme).opacity(0.8))
            .overlay(Capsule().strokeBorder(ink(scheme).opacity(strongBorder ? 0.7 : 0.08),
                                            lineWidth: strongBorder ? 1.5 : 1))
    }
}

struct GameAnnouncement: View {
    static let font = Font.system(size: 18, weight: .bold, design: .rounded)
    let notice: GameplayNotice
    @Environment(\.colorScheme) private var scheme
    var highContrast = false
    var opaque = false

    private var dark: Bool { scheme == .dark }
    private var solid: Bool { opaque || highContrast }
    private var ink: Color {
        if highContrast { return dark ? .white : .black }
        return HUD.ink(scheme)
    }

    private var accent: Color {
        switch notice.kind {
        case .frenzy: return dark ? Color(red: 1, green: 0.66, blue: 0.64)
                                 : Color(red: 0.78, green: 0.09, blue: 0.14)
        case .reward, .activity, .mode, .unlock, .prompt:
            return Color(uiColor: FloatoonArt.indigo(dark))
        }
    }

    var body: some View {
        let chipInk = Color(uiColor: FloatoonArt.ink(!dark))
        HStack(spacing: 10) {
            Group {
                if notice.symbol == GameplayNotice.homingIcon {
                    HomingRocketIcon()
                } else {
                    Image(systemName: notice.symbol)
                        .font(.system(size: 15, weight: .bold))
                }
            }
                .foregroundStyle(chipInk)
                .frame(width: 30, height: 30)
                .background(accent, in: Circle())
                .accessibilityHidden(true)
            Text(notice.title)
                .font(.system(size: 17, weight: .bold, design: .rounded))
                .foregroundStyle(notice.kind == .frenzy ? accent : ink)
            if let value = notice.value {
                Text(value)
                    .font(.system(size: 15, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(chipInk)
                    .padding(.horizontal, 10)
                    .frame(height: 30)
                    .background(accent, in: Capsule())
            }
        }
        .lineLimit(1)
        .padding(.leading, 7)
        .padding(.trailing, notice.value == nil ? 17 : 7)
        .frame(height: 44)
        .background { HUD.capsule(scheme, strongBorder: solid) }
        .accessibilityElement(children: .combine)
    }
}

final class GameTimer: ObservableObject {
    @Published var results: MainScene.Results?
    var practice = false
    private var bestTime = UserDefaults.standard.integer(forKey: MainScene.Results.timeKey)
    var onRecord: (() -> Void)?
    var celebratingRecord: Bool {
        bestTime > 0 && Int(elapsed) == bestTime + 1
    }

    @Published var scoreDisplay = MainScene.ScoreDisplay.ready
    @Published var elapsed: TimeInterval = 0
    @Published private(set) var minutePulse = 0
    var isCelebratingMinute: Bool {
        elapsed >= 60 && elapsed.truncatingRemainder(dividingBy: 60) < 1
    }

    private func updateElapsed(_ time: TimeInterval) {
        let crossed = Int(time / 60) > Int(elapsed / 60)
        let beatRecord = bestTime > 0 && Int(elapsed) <= bestTime && Int(time) > bestTime
        elapsed = time
        if crossed || beatRecord { minutePulse += 1 }
        if beatRecord { onRecord?() }
    }

    private var startTime: TimeInterval?
    private var timer: Timer?
    @Published private(set) var playing = false

    func restorePaused(at time: TimeInterval) {
        pause()
        elapsed = time
        playing = true
    }

    func start() {
        playing = true
        resume()
    }

    func resume() {
        guard playing, startTime == nil else { return }
        startTime = ProcessInfo.processInfo.systemUptime - elapsed
        timer = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] _ in
            guard let self, let startTime = self.startTime else { return }
            self.updateElapsed(ProcessInfo.processInfo.systemUptime - startTime)
        }
    }

    func pause() {
        if let startTime { updateElapsed(ProcessInfo.processInfo.systemUptime - startTime) }
        startTime = nil
        timer?.invalidate()
        timer = nil
    }

    func stop() {
        playing = false
        pause()
    }

    func reset() {
        stop()
        results = nil
        bestTime = practice ? 0 : UserDefaults.standard.integer(forKey: MainScene.Results.timeKey)
        elapsed = 0
    }
}

struct ContentView: View {
    // Temporary test controls. Each tap creates a fresh, isolated round.
    private struct Trial: Identifiable {
        let id = UUID()
        let type: MainScene.Special
    }

    @State private var trial: Trial?

    var body: some View {
        ZStack(alignment: .top) {
            PlayView(practice: nil, covered: trial != nil, controls: controls)
                .allowsHitTesting(trial == nil)
                .accessibilityHidden(trial != nil)
            if let trial {
                PlayView(practice: trial.type, covered: false, controls: controls)
                    .id(trial.id)
            }
        }
    }

    private var controls: some View {
        HStack(spacing: 4) {
            ForEach(MainScene.Special.allCases, id: \.rawValue) { type in
                Button {
                    trial = Trial(type: type)
                } label: {
                    Text(["Plane", "Rocket", "Bat", "Eagle", "Drone"][type.rawValue - 1])
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .frame(maxWidth: .infinity, minHeight: 32)
                        .foregroundStyle(trial?.type == type ? .white : Color.indigo)
                        .background(trial?.type == type ? Color.indigo : Color.white.opacity(0.84), in: Capsule())
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel("Test " + type.title.lowercased())
            }
            if trial != nil {
                Button { trial = nil } label: {
                    Image(systemName: "xmark")
                        .foregroundStyle(.white)
                        .frame(width: 32, height: 32)
                        .background(.indigo, in: Circle())
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel("Exit test")
            }
        }
        .font(.system(size: 13, weight: .bold, design: .rounded))
        .buttonStyle(.plain)
        .frame(maxWidth: 480)
        .padding(.horizontal, 10)
        .padding(.top, 58)
    }
}

// Let UIKit route taps outside the balloon to the SwiftUI controls underneath.
private final class BalloonView: SKView {
    var game: MainScene? {
        didSet { if game !== scene { setNeedsLayout() } }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        // A zero-sized first frame would collapse all cloud and saved positions.
        if let game, game !== scene, !bounds.isEmpty {
            game.size = bounds.size
            presentScene(game)
        }
    }

    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        guard let game = scene as? MainScene else { return false }
        return game.balloonHit(at: game.convertPoint(fromView: point)) != nil
    }
}

private struct GameplayLayer: UIViewRepresentable {
    let scene: MainScene

    func makeUIView(context: Context) -> BalloonView {
        let view = BalloonView()
        view.allowsTransparency = true
        view.isOpaque = false
        view.backgroundColor = .clear
        view.game = scene
        return view
    }

    func updateUIView(_ view: BalloonView, context: Context) {
        view.game = scene
    }
}

private struct SkyView: UIViewRepresentable {
    let scene: MainScene
    @Environment(\.colorScheme) private var scheme

    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.isUserInteractionEnabled = false
        view.clipsToBounds = true
        view.layer.addSublayer(scene.cloudLayer)
        return view
    }

    func updateUIView(_ view: UIView, context: Context) {
        let dark = scheme == .dark
        view.backgroundColor = FloatoonArt.sky(dark)
        scene.setDarkAppearance(dark)
    }
}

private struct PlayView<Controls: View>: View {

    let practice: MainScene.Special?
    let covered: Bool
    let controls: Controls
    @State private var practiceResult: GameplayNotice?
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.colorScheme) private var scheme
    @State private var manuallyPaused = false
    @State private var rewards: [String] = []
    private let achievementIDs = Bundle.main.object(forInfoDictionaryKey: "AchievementIDs") as? [String: String] ?? [:]

    private static func showNext(_ queue: Binding<[String]>, scene: MainScene) {
        guard !queue.wrappedValue.isEmpty else { return }
        scene.run(.sequence([.wait(forDuration: 3), .run { [weak scene] in
            guard let scene, !queue.wrappedValue.isEmpty else { return }
            withAnimation { _ = queue.wrappedValue.removeFirst() }
            showNext(queue, scene: scene)
        }]), withKey: "hideReward")
    }

    private static func report(_ achievementID: String?) {
        guard let achievementID, GKLocalPlayer.local.isAuthenticated else { return }
        let achievement = GKAchievement(identifier: achievementID)
        achievement.percentComplete = 100
        achievement.showsCompletionBanner = false
        GKAchievement.report([achievement]) { error in
            if let error { print("Game Center reporting failed: ", error) }
        }
    }

    @StateObject private var timerModel = GameTimer()
    @State private var scene: MainScene = {
        let scene = MainScene(size: CGSize(width: 390, height: 844))
        scene.scaleMode = .resizeFill
        return scene
    }()

    var body: some View {
        ZStack(alignment: .topTrailing) {
            SkyView(scene: scene)
                .allowsHitTesting(false)
                .ignoresSafeArea()
                .onAppear {
                    timerModel.practice = practice != nil
                    timerModel.onRecord = { [weak scene] in scene?.celebrateRecord() }
                    scene.practice = practice
                    let end = $practiceResult
                    scene.onPracticeEnd = { end.wrappedValue = $0 }
                    if practice == nil && !achievementIDs.isEmpty {
                        GKLocalPlayer.local.authenticateHandler = { [weak scene] controller, error in
                            if let controller {
                                scene?.view?.window?.rootViewController?.present(controller, animated: true)
                            }
                            if let error { print("Game Center authentication failed: ", error) }
                        }
                    }
                    let queue = $rewards
                    scene.onAchievement = { [weak scene, achievementIDs] milestone in
                        guard let scene, scene.practice == nil else { return }
                        let key = "Floatoon.achievement." + milestone.rawValue
                        guard !UserDefaults.standard.bool(forKey: key) else { return }
                        UserDefaults.standard.set(true, forKey: key)
                        withAnimation { queue.wrappedValue.append(milestone.message) }
                        if queue.wrappedValue.count == 1 { Self.showNext(queue, scene: scene) }
                        Self.report(achievementIDs[milestone.rawValue])
                    }
                    scene.onScore = { [weak timerModel] display in timerModel?.scoreDisplay = display }
                    scene.elapsedTime = { [weak timerModel] in timerModel?.elapsed ?? 0 }
                    scene.onReset = { [weak timerModel, weak scene] in
                        scene?.removeAction(forKey: "hideReward")
                        queue.wrappedValue = []
                        timerModel?.reset()
                    }
                    scene.onGameStart = { [weak timerModel] in
                        timerModel?.reset()
                        timerModel?.start()
                    }
                    scene.onGameOver = { [weak timerModel] in timerModel?.stop() }
                    scene.onResults = { [weak timerModel] result in
                        timerModel?.results = result
                    }
                    let paused = $manuallyPaused
                    scene.onRestore = { [weak timerModel] time in
                        paused.wrappedValue = true
                        timerModel?.restorePaused(at: time)
                    }
                }

            if let results = timerModel.results {
                ResultsView(result: results) { scene.playAgain() }
                    // Center against the whole playfield, including asymmetric safe areas.
                    .ignoresSafeArea(.container)
            } else {
                ScoreOverlay(display: timerModel.scoreDisplay)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                    .allowsHitTesting(false)

                Button {
                    manuallyPaused.toggle()
                    setActive(!manuallyPaused && scenePhase == .active)
                } label: {
                    HStack(spacing: 6) {
                        if manuallyPaused { PausePulse() }
                        Text(timeString(timerModel.elapsed)).monospacedDigit()
                    }
                    .font(GameAnnouncement.font)
                    .padding(.horizontal, 12)
                    .frame(minHeight: 44)
                    .contentShape(Capsule())
                }
                .buttonStyle(TimerButtonStyle())
                .modifier(CounterPulse(trigger: timerModel.minutePulse,
                                        celebrating: timerModel.isCelebratingMinute || timerModel.celebratingRecord,
                                        anchor: UnitPoint(x: 0.8, y: 0.5),
                                        flashColor: timerModel.celebratingRecord ? .yellow : .floatoonGreen,
                                        frenzyFill: timerModel.celebratingRecord ? 0 : timerModel.scoreDisplay.frenzyFill(at: timerModel.elapsed)))
                .disabled(!timerModel.playing)
                .accessibilityLabel(manuallyPaused ? "Resume game" : "Pause game")
                .accessibilityValue(timeString(timerModel.elapsed))
                .padding([.top, .trailing], 12)
            }
        }
        .onChange(of: covered) { _, hidden in
            if hidden && timerModel.playing { manuallyPaused = true }
            setActive(!hidden && !manuallyPaused && scenePhase == .active)
        }
        .onDisappear {
            if practice != nil { timerModel.stop() }
        }
        .overlay {
            if let practiceResult {
                GameAnnouncement(notice: practiceResult)
                    .allowsHitTesting(false)
            }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .background && timerModel.playing { manuallyPaused = true }
            setActive(!covered && phase == .active && !manuallyPaused)
        }
        .overlay(alignment: .top) {
            if timerModel.results == nil, let rewardMessage = rewards.first {
                HStack(spacing: 12) {
                    Image(systemName: "trophy.fill").foregroundStyle(scheme == .dark ? .yellow : Color(uiColor: FloatoonArt.ui(0x8C4E18))).font(.title2)
                    Text(rewardMessage)
                        .font(.system(.subheadline, design: .rounded, weight: .semibold))
                        .fixedSize(horizontal: false, vertical: true)
                }
                .foregroundStyle(HUD.ink(scheme))
                .padding(14)
                .background(HUD.surface(scheme).opacity(0.8), in: RoundedRectangle(cornerRadius: 20))
                .padding(.horizontal, 12)
                .padding(.top, 108)
                .transition(.move(edge: .top).combined(with: .opacity))
                .allowsHitTesting(false)
            }
        }
        .overlay(alignment: .top) { controls }
        .overlay {
            GameplayLayer(scene: scene)
                .ignoresSafeArea()
                .allowsHitTesting(!manuallyPaused && timerModel.results == nil)
        }
    }

    private func setActive(_ active: Bool) {
        scene.gameplayActive = active
        if active {
            timerModel.resume()
        } else {
            timerModel.pause()
            scene.saveRound()
        }
    }

    // Keep the time legible even when the pause action is disabled.
    private struct TimerButtonStyle: ButtonStyle {
        func makeBody(configuration: Configuration) -> some View {
            configuration.label.opacity(configuration.isPressed ? 0.7 : 1)
        }
    }

    private struct CounterPulse: ViewModifier {
        let trigger: Int
        let celebrating: Bool
        let anchor: UnitPoint
        var flashColor: Color = .floatoonGreen
        @Environment(\.colorScheme) private var scheme
        var frenzyFill: Double = 0

        func body(content: Content) -> some View {
            content
                .keyframeAnimator(initialValue: CounterValues(), trigger: trigger) { content, pulse in
                    let amount = celebrating && frenzyFill == 0 ? pulse.highlight : 0
                    let ink = Color(red: 0.01, green: 0.14, blue: 0.06)
                    content
                        .foregroundStyle(HUD.ink(scheme).mix(with: ink, by: amount))
                        .background {
                            HUD.capsule(scheme)
                            if frenzyFill > 0 {
                                Color.red
                                    .scaleEffect(x: 1, y: frenzyFill, anchor: .bottom)
                                    .animation(.linear(duration: 0.1), value: frenzyFill)
                                    .clipShape(Capsule())
                            }
                            Capsule().fill(flashColor).opacity(amount)
                        }
                        .scaleEffect(celebrating ? pulse.scale : 1, anchor: anchor)
                } keyframes: { _ in
                    KeyframeTrack(\.scale) {
                        CubicKeyframe(1.15, duration: 0.125, endVelocity: 0)
                        CubicKeyframe(0.88, duration: 0.16, endVelocity: 0)
                        CubicKeyframe(1.10, duration: 0.16, endVelocity: 0)
                        CubicKeyframe(0.93, duration: 0.16, endVelocity: 0)
                        CubicKeyframe(1.05, duration: 0.16, endVelocity: 0)
                        CubicKeyframe(0.97, duration: 0.15, endVelocity: 0)
                        CubicKeyframe(1.0, duration: 0.085, endVelocity: 0)
                    }
                    KeyframeTrack(\.highlight) {
                        CubicKeyframe(1.0, duration: 0.225)
                        LinearKeyframe(1.0, duration: 0.175)
                        CubicKeyframe(0.0, duration: 0.6)
                    }
                }
        }
    }

    private struct ScoreOverlay: View {
        @Environment(\.colorScheme) private var scheme
        let display: MainScene.ScoreDisplay

        var body: some View {
            HStack(spacing: 4) {
                Image(systemName: "star.fill").font(.system(size: 12))
                Text(display.pointsText).monospacedDigit()
                if display.stage == .frenzy && !display.final {
                    Text("×2")
                        .font(.system(size: 12, weight: .heavy, design: .rounded))
                }
            }
            .font(GameAnnouncement.font)
            .lineLimit(1)
            .minimumScaleFactor(0.65)
            .frame(maxWidth: 88, minHeight: 44)
            .padding(.horizontal, 9)
            .foregroundStyle(HUD.ink(scheme))
            .background { HUD.capsule(scheme) }
            .transaction { $0.animation = nil }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(display.final ? "Final score" : "Score")
            .accessibilityValue(display.pointsText)
            .padding(.top, 12)
        }
    }

    private struct ResultsView: View {
        let result: MainScene.Results
        let replay: () -> Void
        @Environment(\.colorScheme) private var scheme
        private var ink: Color { HUD.ink(scheme) }
        private var indigo: Color { Color(uiColor: FloatoonArt.indigo(scheme == .dark)) }

        private var headline: String {
            if result.newTime && result.newScore { return "New time and score records!" }
            if result.newTime { return "New best time!" }
            if result.newScore { return "New high score!" }
            if result.seconds == result.previousTime { return "Matched your best time!" }
            return "Personal bests"
        }

        private func clock(_ seconds: Int) -> String {
            String(format: "%02d:%02d", seconds / 60, seconds % 60)
        }

        private func metric(_ title: String, _ value: String, best: String) -> some View {
            VStack(spacing: 4) {
                Text(title).font(.subheadline.bold())
                Text(value).font(.system(size: 34, weight: .heavy, design: .rounded))
                    .lineLimit(1).minimumScaleFactor(0.55)
                Text("Best " + best).font(.footnote.weight(.semibold))
            }
            .monospacedDigit()
            .frame(maxWidth: .infinity)
            .accessibilityElement(children: .combine)
        }

        private func stat(_ symbol: String, _ title: String, _ value: String) -> some View {
            HStack(spacing: 12) {
                Image(systemName: symbol).foregroundStyle(indigo).frame(width: 24)
                Text(title)
                Spacer()
                Text(value).bold().monospacedDigit()
            }
            .font(.body.weight(.medium))
            .accessibilityElement(children: .combine)
        }

        private var card: some View {
            VStack(spacing: 18) {
                Text("Game Over").font(.system(size: 36, weight: .heavy, design: .rounded))
                Label(headline, systemImage: "trophy.fill")
                    .font(.subheadline.bold())
                    .padding(.horizontal, 14).padding(.vertical, 7)
                    .foregroundStyle(HUD.ink(.light))
                    .background(Color(uiColor: FloatoonArt.ui(0xF1CB88)), in: Capsule())
                HStack(spacing: 4) {
                    metric("Survival time", clock(result.seconds),
                           best: clock(max(result.previousTime, result.seconds)))
                    Rectangle().fill(ink.opacity(0.16)).frame(width: 1, height: 62)
                    metric("Score", result.points.formatted(),
                           best: max(result.points, result.previousScore).formatted())
                }
                let gap = result.previousTime - result.seconds
                if (1...10).contains(gap) {
                    Text("Just \(gap) \(gap == 1 ? "second" : "seconds") shy of your best time!")
                        .font(.subheadline.bold()).foregroundStyle(indigo)
                }
                Divider()
                VStack(spacing: 12) {
                    stat("scope", "Near misses", String(result.nearMisses))
                    stat("bolt.fill", "Best combo", result.combo == 0 ? "—" : "\(result.combo)×")
                    stat("bird.fill", "Birds dodged", String(result.birds))
                    stat("paperplane.fill", "Planes dodged", String(result.planes))
                    stat("flame.fill", "Rockets dodged", String(result.rockets))
                }
                Button(action: replay) {
                    Label("Play Again", systemImage: "arrow.clockwise")
                        .font(.title3.bold()).foregroundStyle(HUD.ink(scheme == .dark ? .light : .dark))
                        .frame(maxWidth: .infinity, minHeight: 54)
                        .background(indigo, in: Capsule())
                }
                .buttonStyle(.plain)
            }
            .fontDesign(.rounded)
            .multilineTextAlignment(.center)
            .foregroundStyle(ink)
            .padding(24)
            .frame(maxWidth: 400)
            .background(HUD.surface(scheme).opacity(0.8), in: RoundedRectangle(cornerRadius: 32))
            .shadow(color: ink.opacity(0.16), radius: 20, y: 12)
            .padding(20)
        }

        var body: some View {
            ViewThatFits(in: .vertical) {
                card.fixedSize(horizontal: false, vertical: true)
                ScrollView { card.frame(maxWidth: .infinity) }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private struct CounterValues {
        var scale: CGFloat = 1
        var highlight: Double = 0
    }

    private struct PausePulse: View {
        @State private var dimmed = false

        var body: some View {
            Image(systemName: "pause.fill")
                .opacity(dimmed ? 0.22 : 1)
                .onAppear {
                    withAnimation(.easeInOut(duration: 1.1).repeatForever(autoreverses: true)) {
                        dimmed = true
                    }
                }
        }
    }

    private func timeString(_ interval: TimeInterval) -> String {
        let intVal = Int(interval)
        let mins = intVal / 60
        let secs = intVal % 60
        return String(format: "%02d:%02d", mins, secs)
    }
}

#Preview {
    ContentView()
}
