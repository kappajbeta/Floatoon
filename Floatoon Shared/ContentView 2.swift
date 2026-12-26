import SwiftUI
import StoreKit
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

    static let snowSky = ui(0xC9CDD2)
    static func sky(_ dark: Bool) -> UIColor { ui(dark ? 0x162538 : 0xCBE8F1) }
    static func cloud(_ dark: Bool) -> UIColor { ui(dark ? 0x30435A : 0xF2F3E9) }
    static func ink(_ dark: Bool) -> UIColor { ui(dark ? 0xF3EFE7 : 0x202D51) }
    static func surface(_ dark: Bool) -> UIColor { ui(dark ? 0x344860 : 0xFFF9E9) }
    static func indigo(_ dark: Bool) -> UIColor { ui(dark ? 0x858BE4 : 0x384582) }
    static let boostOrange = ui(0xF2A15F)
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
                } else if notice.symbol == MainScene.Power.feather.symbol {
                    Image(uiImage: MainScene.Power.plume).resizable().frame(width: 20, height: 20)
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

    var holdingForDrone = false

    func resume() {
        guard !holdingForDrone, playing, startTime == nil else { return }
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
        holdingForDrone = false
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
        var type: MainScene.Special? = nil
        var power: MainScene.Power? = nil
    }

    @State private var trial: Trial?
    @State private var showTests = false
    @State private var verifiedBeta = false

    private var testVisibility: Binding<Bool>? {
        #if DEBUG
        return $showTests
        #else
        return verifiedBeta ? $showTests : nil
        #endif
    }

    var body: some View {
        ZStack(alignment: .top) {
            PlayView(practice: nil, powerTest: nil, covered: trial != nil, testVisibility: testVisibility, controls: controls)
                .allowsHitTesting(trial == nil)
                .accessibilityHidden(trial != nil)
            if testVisibility != nil, let trial {
                PlayView(practice: trial.type, powerTest: trial.power, covered: false, testVisibility: testVisibility, controls: controls)
                    .id(trial.id)
            }
        }
        #if !DEBUG
        .task {
            // A distributed build starts with testing disabled. Only a verified
            // sandbox transaction for this app enables the TestFlight controls.
            guard let result = try? await AppTransaction.shared,
                  case .verified(let app) = result,
                  app.bundleID == Bundle.main.bundleIdentifier,
                  app.environment == .sandbox else { return }
            verifiedBeta = true
        }
        #endif
    }

    private func selectTrial(_ selection: Trial?) {
        showTests = false
        trial = selection
    }

    private var controls: some View {
        VStack(spacing: 0) {
        HStack(spacing: 4) {
            ForEach(MainScene.Special.allCases, id: \.rawValue) { type in
                Button {
                    selectTrial(Trial(type: type))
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
                Button { selectTrial(nil) } label: {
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
        HStack(spacing: 4) {
            ForEach(MainScene.Power.allCases, id: \.self) { power in
                let selected = trial?.power == power
                Button {
                    selectTrial(Trial(power: power))
                } label: {
                    powerImage(power, size: 21)
                        .font(.system(size: 17, weight: .bold))
                        .foregroundStyle(selected ? Color.white : Color(uiColor: power.tint))
                        .frame(maxWidth: .infinity, minHeight: 32)
                        .background(selected ? Color(uiColor: power.tint) : Color.white.opacity(0.84), in: Capsule())
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel("Test " + power.title)
            }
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
    let snowing: Bool
    final class Coordinator { var lastSnow: Bool? }
    func makeCoordinator() -> Coordinator { Coordinator() }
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
        let snowingInLight = snowing && !dark
        let color = snowingInLight ? FloatoonArt.snowSky : FloatoonArt.sky(dark)
        let previous = context.coordinator.lastSnow
        context.coordinator.lastSnow = snowingInLight
        if let previous, previous != snowingInLight, !dark, !scene.isWaitingToStart, !UIAccessibility.isReduceMotionEnabled {
            UIView.animate(withDuration: 1.5, delay: 0, options: [.beginFromCurrentState, .curveEaseInOut]) {
                view.backgroundColor = color
            }
        } else if view.backgroundColor != color {
            view.backgroundColor = color
        }
        scene.setDarkAppearance(dark)
    }
}

private func powerImage(_ item: MainScene.Power, size: CGFloat) -> some View {
    let image = item == .feather ? Image(uiImage: MainScene.Power.plume) : Image(systemName: item.symbol)
    return image.resizable().scaledToFit().frame(width: size, height: size)
}

private struct PowerIntro: View {
    let item: MainScene.Power
    let seconds: Int?
    let practice: Bool
    let resume: () -> Void
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let dark = scheme == .dark
        let ink = HUD.ink(scheme)
        let accent = Color(uiColor: FloatoonArt.indigo(dark))
        let art = Color(uiColor: item.iconColor(dark: dark))
        VStack(spacing: item == .black ? 10 : 16) {
            powerImage(item, size: item == .black ? 36 : 52)
                .foregroundStyle(dark && item == .black ? Color.white : art)
                .accessibilityHidden(true)
            Text(item.title).font(.title.bold()).accessibilityAddTraits(.isHeader)
            if let seconds {
                Label("Lasts \(seconds) seconds", systemImage: "timer")
                    .font(.headline).foregroundStyle(accent)
            }
            Text(item.explanation).font(.body.weight(.medium))
            if item == .black {
                VStack(spacing: 7) {
                    Text("Dodges and near misses earn 0 points.").bold()
                    Text("Normal scoring returns when the boost ends.")
                }
                .font(.subheadline)
                .padding(.vertical, 4)
            }
            Text(practice ? "Resume to try it." : "Touch the icon with your balloon to collect it.")
                .font(.subheadline.weight(.semibold))
            Button(action: resume) {
                Label("Resume", systemImage: "play.fill")
                    .font(.title3.bold()).foregroundStyle(HUD.ink(dark ? .light : .dark))
                    .frame(maxWidth: .infinity, minHeight: 54)
                    .background(accent, in: Capsule())
            }
            .buttonStyle(.plain)
        }
        .fontDesign(.rounded).multilineTextAlignment(.center)
        .foregroundStyle(ink).padding(24).frame(maxWidth: 400)
        .background(HUD.surface(scheme).opacity(0.94), in: RoundedRectangle(cornerRadius: 32))
        .shadow(color: ink.opacity(0.16), radius: 20, y: 12).padding(20)
    }
}

private struct PlayView<Controls: View>: View {
    @State private var intro: (item: MainScene.Power, seconds: Int?)?

    let practice: MainScene.Special?
    let powerTest: MainScene.Power?
    private var testing: Bool { practice != nil || powerTest != nil }
    let covered: Bool
    let testVisibility: Binding<Bool>?
    let controls: Controls
    @State private var practiceResult: GameplayNotice?
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.colorScheme) private var scheme
    @AppStorage(AudioPreference.music) private var musicEnabled = true
    @AppStorage(AudioPreference.effects) private var effectsEnabled = true
    private enum Panel { case balloons, settings }
    @State private var panel: Panel?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage("Floatoon.pauseHintShown") private var pauseHintShown = false
    @State private var showingHint = false
    @State private var manuallyPaused = false
    @State private var rewards: [String] = []
    private static func showNext(_ queue: Binding<[String]>, scene: MainScene) {
        guard !queue.wrappedValue.isEmpty else { return }
        scene.run(.sequence([.wait(forDuration: 3), .run { [weak scene] in
            guard let scene, !queue.wrappedValue.isEmpty else { return }
            withAnimation { _ = queue.wrappedValue.removeFirst() }
            showNext(queue, scene: scene)
        }]), withKey: "hideReward")
    }

    @EnvironmentObject private var localSky: LocalSky
    @StateObject private var timerModel = GameTimer()
    @State private var scene: MainScene = {
        let scene = MainScene(size: CGSize(width: 390, height: 844))
        scene.scaleMode = .resizeFill
        return scene
    }()

    var body: some View {
        ZStack(alignment: .topTrailing) {
            SkyView(snowing: localSky.conditions.fall == .snow, scene: scene)
                .allowsHitTesting(false)
                .ignoresSafeArea()
                .onAppear {
                    timerModel.practice = testing
                    timerModel.onRecord = { [weak scene] in scene?.celebrateRecord() }
                    scene.practice = practice
                    scene.powerTest = powerTest
                    let end = $practiceResult
                    scene.onPracticeEnd = { end.wrappedValue = $0 }
                    if !testing {
                        GKLocalPlayer.local.authenticateHandler = { [weak scene] controller, error in
                            if GKLocalPlayer.local.isAuthenticated { FloatoonCenter.sync() }
                            if let controller {
                                scene?.view?.window?.rootViewController?.present(controller, animated: true)
                            }
                            if let error { print("Game Center authentication failed: ", error) }
                        }
                    }
                    let queue = $rewards
                    scene.onAchievement = { [weak scene] milestone in
                        guard let scene, !scene.testing else { return }
                        let key = "Floatoon.achievement." + milestone.rawValue
                        guard !UserDefaults.standard.bool(forKey: key) else { return }
                        UserDefaults.standard.set(true, forKey: key)
                        withAnimation { queue.wrappedValue.append(milestone.message) }
                        if queue.wrappedValue.count == 1 { Self.showNext(queue, scene: scene) }
                        FloatoonCenter.sync()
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
                    scene.onDroneRespawn = { [weak timerModel, weak scene] holding in
                        timerModel?.holdingForDrone = holding
                        if holding { timerModel?.pause() }
                        else if scene?.gameplayActive == true { timerModel?.resume() }
                    }
                    scene.onGameOver = { [weak timerModel] in timerModel?.stop() }
                    scene.onResults = { [weak timerModel, testing] result in
                        if !testing { FloatoonCenter.submit(result) }
                        timerModel?.results = result
                    }
                    let paused = $manuallyPaused
                    let info = $intro
                    scene.onPowerIntro = { [weak scene, weak timerModel] item, seconds in
                        scene?.gameplayActive = false
                        timerModel?.pause()
                        paused.wrappedValue = true
                        info.wrappedValue = (item, seconds)
                        scene?.saveRound()
                    }
                    scene.onRestore = { [weak timerModel] time in
                        paused.wrappedValue = true
                        timerModel?.restorePaused(at: time)
                    }
                }

            if let results = timerModel.results {
                ResultsView(result: results, paused: false, browse: { panel = .balloons }, settings: { panel = .settings }) { scene.playAgain() }
                    .opacity(panel == nil ? 1 : 0)
                    // Center against the whole playfield, including asymmetric safe areas.
                    .ignoresSafeArea(.container)
            } else {
                let display = timerModel.scoreDisplay
                if display.power != nil, !display.final {
                    let remaining = display.powerEnd - timerModel.elapsed
                    let span = display.powerDuration - MainScene.Power.borderDelay
                    if remaining > 0 && remaining <= span {
                        BoostBorder(progress: min(1, remaining / span))
                            .animation(.linear(duration: 0.1), value: remaining)
                            .ignoresSafeArea()
                            .allowsHitTesting(false)
                            .accessibilityHidden(true)
                    }
                }
                Group {
                    if let testVisibility {
                        Button { testVisibility.wrappedValue.toggle() } label: {
                            ScoreOverlay(display: display)
                                .contentShape(Capsule())
                        }
                        .buttonStyle(.plain)
                        .accessibilityHint(testVisibility.wrappedValue ? "Hide test controls" : "Show test controls")
                    } else {
                        ScoreOverlay(display: display).allowsHitTesting(false)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)

                Button {
                    UIImpactFeedbackGenerator(style: .soft).impactOccurred(intensity: 0.65)
                    manuallyPaused = true
                    setActive(false)
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "pause.fill").imageScale(.small)
                        Text(timeString(timerModel.elapsed)).monospacedDigit()
                    }
                    .font(GameAnnouncement.font)
                    .padding(.horizontal, 12)
                    .frame(minHeight: 44)
                    .contentShape(Capsule())
                    .modifier(CounterPulse(trigger: timerModel.minutePulse,
                                        record: timerModel.celebratingRecord && !timerModel.isCelebratingMinute,
                                        frenzyFill: timerModel.celebratingRecord ? 0 : timerModel.scoreDisplay.frenzyFill(at: timerModel.elapsed)))
                }
                .buttonStyle(TimerButtonStyle())
                .disabled(!timerModel.playing)
                .accessibilityLabel("Pause game")
                .accessibilityValue(timeString(timerModel.elapsed))
                .padding([.top, .trailing], 12)
            }
        }
        .onChange(of: localSky.enabled) { _, enabled in if !enabled { scene.disableStorms() } }
        .onChange(of: localSky.conditions, initial: true) { _, value in scene.weather = value }
        .onChange(of: musicEnabled, initial: true) { _, enabled in scene.musicEnabled = enabled }
        .onChange(of: effectsEnabled, initial: true) { _, enabled in scene.effectsEnabled = enabled }
        .onChange(of: timerModel.playing) { _, playing in
            showingHint = playing && !testing && !manuallyPaused && !pauseHintShown
            if showingHint { pauseHintShown = true }
        }
        .overlay(alignment: .topTrailing) {
            if showingHint && !manuallyPaused && timerModel.elapsed < 4 {
                Text("Tap to pause ↑")
                    .font(.system(.caption, design: .rounded, weight: .semibold))
                    .foregroundStyle(HUD.ink(scheme))
                    .padding(.horizontal, 10).padding(.vertical, 6)
                    .background(HUD.surface(scheme).opacity(0.9), in: Capsule())
                    .padding(.trailing, 12).padding(.top, testVisibility?.wrappedValue == true ? 150 : 64)
                    .allowsHitTesting(false)
            }
        }
        .onChange(of: covered) { _, hidden in
            if hidden && timerModel.playing { manuallyPaused = true }
            setActive(!hidden && !manuallyPaused && scenePhase == .active)
        }
        .onDisappear {
            if testing { scene.gameplayActive = false; timerModel.stop() }
        }
        .overlay {
            if !manuallyPaused, let practiceResult {
                GameAnnouncement(notice: practiceResult)
                    .allowsHitTesting(false)
            }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .background && timerModel.playing { manuallyPaused = true }
            setActive(!covered && phase == .active && !manuallyPaused)
        }
        .overlay(alignment: .top) {
            if !manuallyPaused, timerModel.results == nil, let rewardMessage = rewards.first {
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
                .padding(.top, testVisibility?.wrappedValue == true ? 150 : 64)
                .transition(.move(edge: .top).combined(with: .opacity))
                .allowsHitTesting(false)
            }
        }
        .overlay(alignment: .top) {
            if testVisibility?.wrappedValue == true && !manuallyPaused && timerModel.results == nil {
                controls
            }
        }
        .overlay(alignment: .bottom) {
            if !testing && scene.isWaitingToStart && !timerModel.playing && !manuallyPaused {
                HStack {
                    Button { panel = .balloons } label: {
                        Image(systemName: "balloon.fill")
                            .foregroundStyle(HUD.ink(scheme))
                            .frame(width: 46, height: 46)
                            .background(HUD.surface(scheme), in: Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Balloons")
                    CenterMenu()
                    SettingsButton { panel = .settings }
                }
                    .padding(.bottom, 20)
                    .frame(maxWidth: .infinity)
                    .ignoresSafeArea(.container, edges: .horizontal)
            }
        }
        .overlay {
            GameplayLayer(scene: scene)
                .ignoresSafeArea()
                .allowsHitTesting(!manuallyPaused && timerModel.results == nil)
        }
        .blur(radius: manuallyPaused || panel != nil ? 3 : 0)
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.22), value: manuallyPaused)
        .allowsHitTesting(!manuallyPaused)
        .accessibilityHidden(manuallyPaused)
        .overlay {
            if panel == nil && manuallyPaused && timerModel.playing && timerModel.results == nil {
                Group {
                    if let intro {
                        let card = PowerIntro(item: intro.item, seconds: intro.seconds, practice: testing) {
                            UserDefaults.standard.set(true, forKey: intro.item.introKey + (testing ? ".test" : ""))
                            self.intro = nil
                            resumePlay()
                        }
                        ViewThatFits(in: .vertical) {
                            card.fixedSize(horizontal: false, vertical: true)
                            ScrollView { card.frame(maxWidth: .infinity) }
                        }
                    } else {
                        ResultsView(result: scene.roundStats(seconds: Int(timerModel.elapsed)),
                                    paused: true, browse: { panel = .balloons }, settings: { panel = .settings }, replay: resumePlay)
                            .ignoresSafeArea(.container)
                    }
                }
                .transition(.opacity)
            }
        }
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.22), value: manuallyPaused)
        .allowsHitTesting(panel == nil)
        .accessibilityHidden(panel != nil)
        .overlay {
            if let panel {
                Group {
                    switch panel {
                    case .settings:
                        GameSettings(close: closePanel)
                    case .balloons:
                        BalloonCollection(close: closePanel)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .ignoresSafeArea(.container, edges: .horizontal)
                .accessibilityAddTraits(.isModal)
                .accessibilityAction(.escape, closePanel)
                .transition(.opacity)
            }
        }
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.22), value: panel)
    }

    private func closePanel() {
        if panel == .balloons { scene.refreshBalloon() }
        panel = nil
    }

    private func resumePlay() {
        manuallyPaused = false
        setActive(!covered && scenePhase == .active)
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
        @Environment(\.accessibilityReduceMotion) private var reduceMotion
        func makeBody(configuration: Configuration) -> some View {
            configuration.label
                .brightness(configuration.isPressed ? -0.09 : 0)
                .scaleEffect(configuration.isPressed && !reduceMotion ? 0.95 : 1)
                .animation(reduceMotion ? nil : .easeOut(duration: 0.09), value: configuration.isPressed)
        }
    }

    private struct CounterPulse: ViewModifier {
        @Environment(\.accessibilityReduceMotion) private var reduceMotion
        let trigger: Int
        var record = false
        var bounce = true
        @Environment(\.colorScheme) private var scheme
        var frenzyFill: Double = 0

        func body(content: Content) -> some View {
            content
                .keyframeAnimator(initialValue: CounterValues(), trigger: trigger) { content, pulse in
                    let amount = pulse.highlight
                    let ink = HUD.ink(scheme)
                    let surface = HUD.surface(scheme)
                    let foreground = ink.mix(with: record ? HUD.ink(.light) : surface, by: amount)
                    let background = surface.mix(with: record ? .yellow : ink, by: amount)
                    content
                        .foregroundStyle(foreground)
                        .background {
                            Capsule().fill(background.opacity(0.8))
                                .overlay(Capsule().strokeBorder(foreground.opacity(0.08), lineWidth: 1))
                            if frenzyFill > 0 {
                                Color.red
                                    .scaleEffect(x: 1, y: frenzyFill, anchor: .bottom)
                                    .animation(.linear(duration: 0.1), value: frenzyFill)
                                    .clipShape(Capsule())
                                    .opacity(1 - amount)
                            }
                        }
                        .scaleEffect(bounce && !reduceMotion ? pulse.scale : 1)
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
                        CubicKeyframe(1.0, duration: 0.25, endVelocity: 0)
                        CubicKeyframe(0.0, duration: 0.25, endVelocity: 0)
                    }
                }
        }
    }

    private struct BoostBorder: View {
        let progress: Double
        private let width: CGFloat = 3.78
        private let color = Color(uiColor: FloatoonArt.boostOrange)

        private func radii(_ proxy: GeometryProxy) -> RectangleCornerRadii {
            let corners = proxy.containerCornerInsets
            if #available(iOS 27, *), var radii = proxy.concentricCornerRadii {
                // Keep the Duo cover's hinge edge square.
                if max(radii.topLeading, radii.bottomLeading) <= 10 &&
                    min(radii.topTrailing, radii.bottomTrailing) > 24 {
                    radii.topLeading = 0
                    radii.bottomLeading = 0
                }
                return radii
            }
            // Older systems include status items in the top corner insets.
            let left = corners.bottomLeading.width
            let right = corners.bottomTrailing.width
            return RectangleCornerRadii(topLeading: left, bottomLeading: left,
                                        bottomTrailing: right, topTrailing: right)
        }

        var body: some View {
            GeometryReader { proxy in
                UnevenRoundedRectangle(cornerRadii: radii(proxy), style: .continuous)
                    .inset(by: width / 2)
                    .trim(from: 0, to: progress)
                    .stroke(color, style: StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .miter))
            }
        }
    }

    private struct ScoreOverlay: View {
        let display: MainScene.ScoreDisplay

        var body: some View {
            HStack(spacing: 4) {
                Image(systemName: "star.fill").font(.system(size: 12))
                Text(display.pointsText).monospacedDigit()
                if (display.stage == .frenzy || display.power == .double) && !display.final {
                    Text(display.stage == .frenzy && display.power == .double ? "×4" : "×2")
                        .font(.system(size: 12, weight: .heavy, design: .rounded))
                }
            }
            .font(GameAnnouncement.font)
            .lineLimit(1)
            .minimumScaleFactor(0.65)
            .frame(maxWidth: 88, minHeight: 44)
            .padding(.horizontal, 9)
            .transaction { $0.animation = nil }
            .modifier(CounterPulse(trigger: display.dodgePulse, bounce: display.plainDodge))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(display.final ? "Final score" : "Score")
            .accessibilityValue(display.pointsText)
            .padding(.top, 12)
        }
    }

    private struct ResultsView: View {
        let result: MainScene.Results
        let paused: Bool
        let browse: () -> Void
        let settings: () -> Void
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
                Text(paused ? "Paused" : "Game Over").font(.system(size: 36, weight: .heavy, design: .rounded))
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
                if !paused && (1...10).contains(gap) {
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
                HStack { CollectionButton(open: browse); CenterMenu(); SettingsButton(open: settings) }
                Button(action: replay) {
                    Label(paused ? "Resume" : "Play Again", systemImage: paused ? "play.fill" : "arrow.clockwise")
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
            .background((scheme == .dark ? Color(uiColor: FloatoonArt.sky(true)).mix(with: .black, by: 0.3) : HUD.surface(scheme)).opacity(0.8), in: RoundedRectangle(cornerRadius: 32))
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


private struct CollectionButton: View {
    let open: () -> Void
    @Environment(\.colorScheme) private var scheme
    @AppStorage(BalloonStyle.pointsKey) private var total = 0.0
    var body: some View {
        Button(action: open) {
            HStack(spacing: 8) {
                Image(systemName: "balloon.fill")
                Text("Balloons")
                Text("\(BalloonStyle.allCases.filter { Double($0.cost) <= total }.count)/\(BalloonStyle.allCases.count)")
                    .opacity(0.7)
                Image(systemName: "chevron.right").font(.caption.bold())
            }
            .font(.system(.subheadline, design: .rounded, weight: .bold))
            .foregroundStyle(HUD.ink(scheme))
            .padding(.horizontal, 18).frame(minHeight: 46)
            .background(HUD.surface(scheme).opacity(0.9), in: Capsule())
        }.buttonStyle(.plain)
    }
}

private struct BalloonCollection: View {
    let close: () -> Void
    @Environment(\.colorScheme) private var scheme
    @AppStorage(BalloonStyle.pointsKey) private var total = 0.0
    @AppStorage(BalloonStyle.choiceKey) private var choice = BalloonStyle.lime.rawValue
    private var dark: Bool { scheme == .dark }
    private var ink: Color { HUD.ink(scheme) }
    private var accent: Color { Color(uiColor: FloatoonArt.indigo(dark)) }

    var body: some View {
        let styles = BalloonStyle.allCases
        let next = styles.first { Double($0.cost) > total }
        let previous = styles.last { Double($0.cost) <= total } ?? .lime
        VStack(spacing: 14) {
            Text("Balloons").font(.largeTitle.bold()).accessibilityAddTraits(.isHeader)
            ScrollView {
                VStack(spacing: 0) {
                    VStack(spacing: 10) {
                        Label("\(Int(total).formatted()) lifetime points", systemImage: "star.fill")
                            .font(.headline)
                        if let next {
                            ProgressView(value: total - Double(previous.cost), total: Double(next.cost - previous.cost))
                                .tint(accent)
                            Text("\((next.cost - Int(total)).formatted()) more to unlock \(next.rawValue)")
                        } else {
                            Text("All balloons unlocked")
                        }
                    }
                    .font(.subheadline.weight(.medium))
                    .padding(16).frame(maxWidth: .infinity)
                    .background(HUD.surface(scheme), in: RoundedRectangle(cornerRadius: 22))
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 84), spacing: 10)], spacing: 10) {
                        ForEach(styles, id: \.self) { item in
                            let locked = total < Double(item.cost)
                            let selected = BalloonStyle.selected == item
                            Button {
                                choice = item.rawValue
                                close()
                            } label: {
                                VStack(spacing: 5) {
                                    Image(uiImage: item.image(dark)).resizable().scaledToFit()
                                        .frame(height: 58)
                                        .background {
                                            if let halo = item.halo {
                                                Image(uiImage: halo).resizable().scaledToFit()
                                                    .frame(width: 74, height: 83).offset(y: -3)
                                            }
                                        }
                                    Text(item.rawValue).font(.subheadline.bold())
                                    HStack(spacing: 3) {
                                        if locked { Image(systemName: "lock.fill") }
                                        Text(locked ? item.cost.formatted() : (selected ? "Selected" : "Choose"))
                                    }.font(.caption.bold()).opacity(0.8)
                                }
                                .lineLimit(1).minimumScaleFactor(0.7)
                                .padding(.vertical, 9).frame(maxWidth: .infinity)
                                .background(HUD.surface(scheme).opacity(locked ? 0.64 : 1), in: RoundedRectangle(cornerRadius: 20))
                                .overlay(RoundedRectangle(cornerRadius: 20).strokeBorder(selected ? accent : .clear, lineWidth: 3))
                            }
                            .buttonStyle(.plain).disabled(locked)
                            .accessibilityLabel(item.rawValue + (locked ? ", unlock at \(item.cost) points" : selected ? ", selected" : ", choose"))
                        }
                    }.padding(.vertical, 10)
                    Text("Earn points across regular games. Choosing a balloon keeps all your points.")
                        .font(.footnote).multilineTextAlignment(.center).padding(.horizontal)
                }
            }
            .scrollBounceBehavior(.basedOnSize)
            PanelDone(close: close)
        }
        .frame(maxHeight: 680)
        .modifier(PanelSurface())
    }
}

private enum FloatoonCenter {
    static let prefix = "com.coderunner.Floatoon."
    static func sync() {
        let player = GKLocalPlayer.local
        guard player.isAuthenticated else { return }
        let defaults = UserDefaults.standard
        let key = "Floatoon.synced." + player.gamePlayerID + "."
        let items = MainScene.Milestone.allCases.filter {
            defaults.bool(forKey: "Floatoon.achievement." + $0.rawValue) && !defaults.bool(forKey: key + $0.rawValue)
        }
        guard !items.isEmpty else { return }
        let achievements = items.map { item in
            let achievement = GKAchievement(identifier: prefix + item.rawValue)
            achievement.percentComplete = 100
            achievement.showsCompletionBanner = false
            return achievement
        }
        GKAchievement.report(achievements) { error in
            if let error { print("Game Center achievements:", error); return }
            for item in items { defaults.set(true, forKey: key + item.rawValue) }
        }
    }

    static func submit(_ result: MainScene.Results) {
        let player = GKLocalPlayer.local
        guard player.isAuthenticated else { return }
        let scores = ["survival": result.seconds, "score": Int(result.points),
                      "nearMisses": result.nearMisses, "singleLife": result.longestLife]
        for (name, value) in scores where value > 0 {
            let id = prefix + name
            // An inactive weekly period must not block an all-time submission.
            for board in [id, id + ".weekly"] {
                GKLeaderboard.submitScore(value, context: 0, player: player, leaderboardIDs: [board]) { error in
                    if let error { print("Game Center leaderboard", board, error) }
                }
            }
        }
    }
}

private enum AudioPreference {
    static let music = "Floatoon.musicEnabled"
    static let effects = "Floatoon.effectsEnabled"
}

private struct PanelSurface: ViewModifier {
    @Environment(\.colorScheme) private var scheme
    func body(content: Content) -> some View {
        let surface = scheme == .dark ? Color(uiColor: FloatoonArt.sky(true)).mix(with: .black, by: 0.3) : HUD.surface(scheme)
        content
            .fontDesign(.rounded)
            .foregroundStyle(HUD.ink(scheme))
            .padding(24)
            .frame(maxWidth: 400)
            .background(surface.opacity(0.8), in: RoundedRectangle(cornerRadius: 32))
            .shadow(color: HUD.ink(scheme).opacity(0.16), radius: 20, y: 12)
            .padding(20)
    }
}

private struct PanelDone: View {
    let close: () -> Void
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        Button(action: close) {
            Text("Done")
                .font(.title3.bold())
                .foregroundStyle(HUD.ink(scheme == .dark ? .light : .dark))
                .frame(maxWidth: .infinity, minHeight: 54)
                .background(Color(uiColor: FloatoonArt.indigo(scheme == .dark)), in: Capsule())
        }
        .buttonStyle(.plain)
    }
}

private struct SettingsButton: View {
    @Environment(\.colorScheme) private var scheme
    let open: () -> Void

    var body: some View {
        Button(action: open) {
            Image(systemName: "gearshape.fill")
                .foregroundStyle(HUD.ink(scheme))
                .frame(width: 46, height: 46)
                .background(HUD.surface(scheme), in: Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Settings")
    }
}

private struct AudioSwitch: ToggleStyle {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    func makeBody(configuration: Configuration) -> some View {
        Button { configuration.isOn.toggle() } label: {
            HStack(spacing: 10) {
                configuration.label
                Spacer(minLength: 0)
                Capsule()
                    .fill(configuration.isOn ? Color(uiColor: BalloonStyle.lime.color(scheme == .dark)) : HUD.ink(scheme).opacity(0.35))
                    .frame(width: 52, height: 30)
                    .overlay(alignment: configuration.isOn ? .trailing : .leading) {
                        Circle().fill(.white).frame(width: 24, height: 24).padding(3)
                    }
                    .animation(reduceMotion ? nil : .easeOut(duration: 0.16), value: configuration.isOn)
            }
            .frame(minHeight: 48)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityRepresentation {
            Toggle(isOn: configuration.$isOn) { configuration.label }.toggleStyle(.switch)
        }
    }
}

private struct GameSettings: View {
    @Environment(\.colorScheme) private var scheme
    @EnvironmentObject private var sky: LocalSky
    let close: () -> Void
    @AppStorage(AudioPreference.music) private var music = true
    @AppStorage(AudioPreference.effects) private var effects = true

    private var card: some View {
        VStack(spacing: 18) {
            Text("Settings").font(.largeTitle.bold()).accessibilityAddTraits(.isHeader)
            VStack(spacing: 14) {
                VStack(spacing: 2) {
                    Toggle(isOn: $music) { Label("Background Music", systemImage: "music.note") }
                    Divider()
                    Toggle(isOn: $effects) { Label("Sound Effects", systemImage: "speaker.wave.2.fill") }
                }
                .padding(.horizontal, 12).padding(.vertical, 4)
                .background(HUD.ink(scheme).opacity(0.06), in: RoundedRectangle(cornerRadius: 18))

                VStack(spacing: 2) {
                    Menu {
                        Picker("Appearance", selection: Binding(get: { sky.appearance }, set: sky.setAppearance)) {
                            ForEach(GameAppearance.available, id: \.self) { mode in
                                Text(mode.rawValue).tag(mode)
                            }
                        }
                    } label: {
                        HStack(spacing: 5) {
                            Label("Appearance", systemImage: "circle.lefthalf.filled")
                            Spacer(minLength: 0)
                            Text(sky.appearance.rawValue).font(.subheadline)
                            Image(systemName: "chevron.up.chevron.down").font(.caption2.bold())
                        }
                        .foregroundStyle(HUD.ink(scheme))
                        .frame(minHeight: 48)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    if GameFeatures.localConditions {
                        Divider()
                        Toggle(isOn: Binding(get: { sky.enabled }, set: sky.setEnabled)) {
                            Label("Local Conditions", systemImage: "cloud.sun.fill")
                        }
                    }
                }
                .padding(.horizontal, 12).padding(.vertical, 4)
                .background(HUD.ink(scheme).opacity(0.06), in: RoundedRectangle(cornerRadius: 18))
                if GameFeatures.localConditions {
                    if !sky.status.isEmpty {
                        Text(sky.status).font(.footnote)
                        if !sky.enabled, let url = URL(string: UIApplication.openSettingsURLString) {
                            Link("Open Settings", destination: url)
                        }
                    }
                    Link("Weather data by Open-Meteo", destination: URL(string: "https://open-meteo.com/")!)
                        .font(.caption)
                }
            }
            .font(.headline)
            .toggleStyle(AudioSwitch())
            PanelDone(close: close)
        }
        .modifier(PanelSurface())
    }

    var body: some View {
        ViewThatFits(in: .vertical) {
            card.fixedSize(horizontal: false, vertical: true)
            ScrollView { card.frame(maxWidth: .infinity) }
        }
    }
}

private struct CenterMenu: View {
    @Environment(\.colorScheme) private var scheme
    @State private var signedOut = false
    private func show(_ state: GKGameCenterViewControllerState) {
        guard GKLocalPlayer.local.isAuthenticated else { signedOut = true; return }
        GKAccessPoint.shared.trigger(state: state) {}
    }
    var body: some View {
        Menu {
            Button("Leaderboards", systemImage: "chart.bar.fill") { show(.leaderboards) }
            Button("Achievements", systemImage: "medal.fill") { show(.achievements) }
        } label: {
            Image(systemName: "trophy.fill").foregroundStyle(HUD.ink(scheme))
                .frame(width: 46, height: 46).background(HUD.surface(scheme), in: Circle())
        }
        .accessibilityLabel("Game Center")
        .alert("Game Center unavailable", isPresented: $signedOut) {
            Button("OK", role: .cancel) {}
        } message: { Text("Check your Game Center sign-in in Settings and your internet connection.") }
    }
}
