import SpriteKit
import SwiftUI
import AVFoundation
import Speech
import Accelerate

final class MainScene: SKScene {
    // Crossfade passages of the original recording on a shared phrase grid.
    private final class Driftwood {
        enum Passage: String, CaseIterable { case Air, Wood, Bloom, Rest }
        private var tracks: [Passage: AVAudioPlayer] = [:]
        private var current: Passage?
        private var nextChange = 0.0
        private var lastMode = ""
        private var pending: [Passage: DispatchWorkItem] = [:]

        init() {
            for part in Passage.allCases {
                guard let url = Bundle.main.url(forResource: "Drift" + part.rawValue, withExtension: "wav"),
                      let track = try? AVAudioPlayer(contentsOf: url) else { continue }
                track.numberOfLoops = -1
                track.enableRate = true
                track.volume = 0
                track.prepareToPlay()
                tracks[part] = track
            }
        }

        private func fade(_ part: Passage, over duration: Double) {
            guard let track = tracks[part] else { return }
            pending[part]?.cancel()
            track.setVolume(0, fadeDuration: duration)
            let stop = DispatchWorkItem { [weak track] in track?.pause() }
            pending[part] = stop
            DispatchQueue.main.asyncAfter(deadline: .now() + duration, execute: stop)
        }

        func quiet(_ duration: Double) {
            for part in tracks.keys where tracks[part]?.isPlaying == true { fade(part, over: duration) }
            lastMode = ""
        }

        func update(_ time: Double, stage: Pacing.Stage, special: Bool) {
            let mode = special ? "special" : stage.rawValue
            guard mode != lastMode || time >= nextChange else { return }
            let tier = Int(time / 300)
            var rate: Float = 1
            var level: Float = 0.34
            let part: Passage
            if special {
                part = .Bloom
                rate = 0.88
                level = 0.27
            } else {
                switch stage {
                case .relief, .breather:
                    part = .Rest
                    level = 0.23
                case .anticipation:
                    part = .Wood
                    rate = 1.08
                case .frenzy:
                    part = .Bloom
                    rate = 1.22
                case .normal:
                    if time < 30 { part = .Air }
                    else if time < 120 { part = .Wood }
                    else {
                        let choices: [Passage] = tier.isMultiple(of: 2) ? [.Wood, .Bloom, .Air] : [.Bloom, .Rest, .Wood]
                        part = choices.filter { $0 != current }.randomElement() ?? .Wood
                        rate = min(1.1, 1 + Float(tier) * 0.015)
                    }
                }
            }
            lastMode = mode
            nextChange = time + Double.random(in: 11...19)
            if time < 30 { nextChange = min(nextChange, 30) }
            else if time < 120 { nextChange = min(nextChange, 120) }
            else { nextChange = min(nextChange, Double(tier + 1) * 300) }
            guard let track = tracks[part] else { return }
            let old = current
            if let old, old != part {
                let offset = tracks[old]?.currentTime ?? 0
                fade(old, over: 0.65)
                track.currentTime = offset.truncatingRemainder(dividingBy: 2.857)
            }
            pending.removeValue(forKey: part)?.cancel()
            current = part
            track.rate = rate
            if !track.isPlaying { track.volume = 0; track.play() }
            track.setVolume(level, fadeDuration: 0.65)
        }
    }

    private static let soundtrack = Driftwood()
    private var music: Driftwood { Self.soundtrack }
    static func titleMusic(_ enabled: Bool) {
        if enabled {
            try? AVAudioSession.sharedInstance().setCategory(.ambient)
            soundtrack.update(0, stage: .normal, special: false)
        } else { soundtrack.quiet(0.2) }
    }

    private enum Cue: String, CaseIterable {
        case warning = "Warning-A", pop = "Pop", frenzy = "Frenzy"
        case life = "Life", unlock = "Unlock", record = "Record", gameOver = "GameOver"
        case pickup = "Pickup", celebration = "Celebration", survival = "Survival", perfectFrenzy = "PerfectFrenzy", nearMiss = "NearMiss"
    }
    private var players: [Cue: AVAudioPlayer] = [:]

    private var rainPlayer: AVAudioPlayer?
    private var rainFade: DispatchWorkItem?

    private func syncRain() {
        let audible = weather.fall == .rain && effectsEnabled && gameplayActive && phase != .over && view != nil
        if !audible {
            guard let player = rainPlayer, player.isPlaying, rainFade == nil else { return }
            let duration = gameplayActive && effectsEnabled ? 0.65 : 0.12
            player.setVolume(0, fadeDuration: duration)
            let fade = DispatchWorkItem { [weak self, weak player] in
                player?.pause()
                self?.rainFade = nil
            }
            rainFade = fade
            DispatchQueue.main.asyncAfter(deadline: .now() + duration, execute: fade)
            return
        }
        if rainPlayer == nil, let url = Bundle.main.url(forResource: "Mist", withExtension: "wav") {
            rainPlayer = try? AVAudioPlayer(contentsOf: url)
            rainPlayer?.numberOfLoops = -1
        }
        guard let player = rainPlayer, !player.isPlaying || rainFade != nil else { return }
        rainFade?.cancel()
        rainFade = nil
        player.pan = phase == .ready ? 0 : balloonPan * 0.25
        if !player.isPlaying {
            player.volume = 0
            player.play()
        }
        player.setVolume(0.28, fadeDuration: 0.8)
    }

    var musicEnabled = true {
        didSet { if !musicEnabled { music.quiet(0.22) } }
    }
    var effectsEnabled = true {
        didSet {
            syncRain()
            if !effectsEnabled {
                players.values.forEach { $0.stop() }
                trackingUntil.removeAll()
            }
        }
    }

    private func prepareSounds() {
        try? AVAudioSession.sharedInstance().setCategory(.ambient)
        for cue in Cue.allCases {
            guard let url = Bundle.main.url(forResource: cue.rawValue, withExtension: "wav"),
                  let player = try? AVAudioPlayer(contentsOf: url) else { continue }
            player.volume = 0.65
            player.prepareToPlay()
            players[cue] = player
        }
    }

    private var trackingUntil: [Cue: TimeInterval] = [:]
    private var balloonPan: Float {
        let travel = size.width / 2 - Flight.rx
        guard travel > 0 else { return 0 }
        // Keep a little signal on the far channel for comfortable headphone playback.
        return 0.85 * Float(max(-1, min(1, (flight.point.x - size.width / 2) / travel)))
    }

    private func trackSounds() {
        if let rainPlayer, weather.fall == .rain, effectsEnabled {
            let target = balloonPan * 0.25
            if abs(rainPlayer.pan - target) > 0.01 { rainPlayer.pan = target }
        }
        guard !trackingUntil.isEmpty else { return }
        let now = ProcessInfo.processInfo.systemUptime
        let pan = balloonPan
        for (cue, end) in trackingUntil {
            if now >= end { trackingUntil[cue] = nil }
            else if let player = players[cue], abs(player.pan - pan) >= 0.01 {
                player.pan = pan
            }
        }
    }

    private func sound(_ cue: Cue) {
        guard effectsEnabled, gameplayActive, let player = players[cue] else { return }
        player.currentTime = 0
        player.pan = balloonPan
        if player.play() {
            trackingUntil[cue] = ProcessInfo.processInfo.systemUptime + player.duration
        }
    }

    private let tapImpact = UIImpactFeedbackGenerator(style: .soft)
    private let passImpact = UIImpactFeedbackGenerator(style: .light)
    private let popImpact = UIImpactFeedbackGenerator(style: .rigid)
    private let milestone = UINotificationFeedbackGenerator()
    private var lastPassFeedback = -Double.infinity

    func celebrateRecord() {
        guard gameplayActive, phase == .flying else { return }
        sound(.record)
        milestone.notificationOccurred(.success)
    }

    var onAchievement: ((Milestone) -> Void)?
    private var nextLifeAt: TimeInterval = 300
    private var darkAppearance = false
    private var lifeColor: UIColor { BalloonStyle.lime.color(darkAppearance) }
    private var lifeTexture: SKTexture { texture(for: .lime) }
    private var balloonTextures: [BalloonStyle: SKTexture] = [:]
    var gameplayActive = true {
        didSet {
            lastTime = nil
            syncRain()
            if !gameplayActive { music.quiet(0.22) }
            if !gameplayActive { players.values.forEach { $0.stop() } }
            if !gameplayActive { removeAction(forKey: "popHapticTail") }
            isPaused = !gameplayActive
            if gameplayActive { view?.isPaused = false }
        }
    }
    var onGameStart: (() -> Void)?
    var onReset: (() -> Void)?
    var onDroneRespawn: ((Bool) -> Void)?
    var onGameOver: (() -> Void)?
    var onResults: ((Results) -> Void)?

    private enum Phase { case ready, flying, popping, over }
    private var phase = Phase.ready { didSet { syncRain() } }
    var isWaitingToStart: Bool { phase == .ready }
    private let balloon = SKNode()
    private let message = SKSpriteNode()
    // Keep the color indices stable for rounds saved by earlier builds.
    private var palette: [UIColor] {
        let colors: [UInt32] = darkAppearance
            ? [0x858BE4, 0xB593DB, 0xE4AE60, 0xDC91BB, 0xFA7768, 0x95C772]
            : [0x384582, 0x725091, 0xA85919, 0x854861, 0xBE4B3C, 0x477345]
        return colors.map(FloatoonArt.ui)
    }
    private var threadColor: UIColor {
        powers.active == .black ? .darkGray : balloonColor
    }

    private var balloonColor: UIColor {
        powers.active == .black ? Power.black.tint : style.color(darkAppearance)
    }

    func setDarkAppearance(_ dark: Bool) {
        guard darkAppearance != dark else { return }
        darkAppearance = dark
        rebuildFall()
        if let item = powers.pickup { token?.texture = pickupTexture(item) }
        balloonTextures.removeAll()
        for (i, shape) in cloudShapes.enumerated() {
            shape.fillColor = i == charged ? stormFill : FloatoonArt.cloud(dark).cgColor
        }
        if let body = balloon.childNode(withName: "body") as? SKSpriteNode {
            body.texture = (powers.active == .black ? blackTexture : texture(for: style))
            (balloon.childNode(withName: "thread") as? SKShapeNode)?.strokeColor = threadColor
        }
        for life in lives { life.texture = lifeTexture }
        announcementTextures.removeAll()
        guard balloon.parent != nil else { return }
        if phase == .ready {
            showStartPrompt()
        } else {
            updateAnnouncements(at: elapsedTime())
        }
    }
    private var style = BalloonStyle.selected
    private let lifeRow = SKNode()
    private var lives: [SKSpriteNode] = []
    // Coordinates belong to the last rendered playfield, not app-switcher layouts.
    private var playfield: CGSize = .zero
    private var lastTime: TimeInterval?
    private var remainder = 0.0
    fileprivate enum Kind: String, Codable, CaseIterable {
        case bird, plane, firework

        var unlock: TimeInterval {
            switch self {
            case .bird: return 0
            case .plane: return 75
            case .firework: return 150
            }
        }

        var speedFactor: CGFloat {
            switch self {
            case .bird: return 1
            case .plane: return 1.1
            case .firework: return 1.1 * 1.1 * 1.1
            }
        }

        // Enclose the full sprite at any rotation, including wing motion and flame.
        var clearanceRadius: CGFloat {
            switch self {
            case .bird: return 25
            case .plane: return 30
            case .firework: return 34
            }
        }

        func sizeScale(for special: Special?) -> CGFloat {
            if self == .plane { return 0.7 }
            if special == .eagle { return 1.44 }
            return special == .homing ? 0.9 : 1
        }

        // Every launch enters from a side. Match visible edge-to-contact time
        // for a centered balloon, excluding the two 40-point staging margins.
        func visibleFraction(width: CGFloat, special: Special?) -> CGFloat {
            let span = width + 80
            let hit = Flight.rx + 12 * sizeScale(for: special)
            let edge = 40 / span
            let contact = 0.5 - hit / span
            if self == .plane {
                return timeFraction(for: contact) - timeFraction(for: edge)
            }
            return contact - edge
        }

        func crossingDuration(width: CGFloat, special: Special? = nil) -> CGFloat {
            let reference: CGFloat = 390
            let w = max(240, width)
            let baseline = 5.6 / (1.10 * speedFactor)
            let referenceFraction = visibleFraction(width: reference, special: special)
            let fraction = visibleFraction(width: w, special: special)
            // Regular flights include the art-specific vertical rise in their
            // nominal path length. Looping planes use the straight span.
            let rise = special == nil ? rise(1) : 0
            let correction = hypot(1, rise / (w + 80)) / hypot(1, rise / (reference + 80))
            return baseline * referenceFraction / fraction * correction
        }

        // Horizontal progress is normalized to a full crossing. Planes shed
        // initial speed, then settle into a shallow, gently undulating glide.
        func progress(_ u: CGFloat) -> CGFloat {
            self == .plane ? u + 0.52 * u * (1 - u) : u
        }

        // Invert horizontal progress for both the screen edge and the aim point.
        func timeFraction(for fraction: CGFloat) -> CGFloat {
            var low: CGFloat = 0
            var high: CGFloat = 1
            for _ in 0..<24 {
                let mid = (low + high) / 2
                if progress(mid) < fraction { low = mid } else { high = mid }
            }
            return (low + high) / 2
        }

        func rise(_ u: CGFloat) -> CGFloat {
            switch self {
            case .bird: return 0
            case .plane: return 19 * (1 - exp(-9 * u)) - 79 * u + 7 * sin(3 * .pi * u)
            case .firework: return 125 * u
            }
        }
    }

    private struct LaunchRegion: Equatable {
        let left: Bool
        let band: Int

        static let all = [true, false].flatMap { side in
            (0..<3).map { LaunchRegion(left: side, band: $0) }
        }

        private init(left: Bool, band: Int) {
            self.left = left
            self.band = band
        }

        func allows(_ kind: Kind) -> Bool {
            switch kind {
            case .bird: return band == 1
            case .firework, .plane: return band != 2
            }
        }

        init(entry: CGPoint, height: CGFloat) {
            left = entry.x == 0
            band = min(2, max(0, Int(entry.y * 3 / height)))
        }
    }

    private func shotLimit(at elapsed: TimeInterval) -> Int { elapsed < 30 ? 1 : pacing.stage.limit }

    private func canLaunch(from entry: CGPoint, in bounds: CGSize, at elapsed: TimeInterval) -> Bool {
        guard shots.count < shotLimit(at: elapsed) else { return false }
        let region = LaunchRegion(entry: entry, height: bounds.height)
        return !shots.contains { LaunchRegion(entry: $0.entry, height: bounds.height) == region }
    }

    // Temporary encounter tests run in their own scene, without a checkpoint.
    var practice: Special?
    var powerTest: Power?
    var testing: Bool { practice != nil || powerTest != nil }
    var onPracticeEnd: ((GameplayNotice) -> Void)?

    enum Special: Int, CaseIterable, Codable {
        case loop = 1, homing, bat, eagle, drone

        var unlock: Double { Double(rawValue) * 300 }
        var limit: Int { [3, 2, 3, 2, 1][rawValue - 1] }
        var points: Double { [40, 50, 60, 80, 100][rawValue - 1] }
        var title: String {
            ["Looping planes", "Homing fireworks", "Bat swarm", "Diving eagles", "Drone chase"][rawValue - 1]
        }
        var symbol: String {
            ["paperplane.fill", GameplayNotice.homingIcon, "wave.3.right", "bird.fill", "viewfinder"][rawValue - 1]
        }
        fileprivate var base: Kind {
            switch self {
            case .loop: return .plane
            case .homing: return .firework
            default: return .bird
            }
        }
        func speed(width: CGFloat) -> CGFloat {
            let hit = Flight.rx + 12 * base.sizeScale(for: self)
            let scale = (max(240, width) / 2 - hit) / (390 / 2 - hit)
            let baseSpeed = 470 * 1.10 / 5.6 * scale
            switch self {
            case .loop: return (width + 80) / base.crossingDuration(width: width, special: self)
            case .eagle: return baseSpeed * 1.4
            case .drone: return Flight.tapSpeed * 0.95 * scale
            case .homing: return baseSpeed * base.speedFactor * 1.10
            case .bat: return baseSpeed
            }
        }
    }

    private struct Encounter: Codable {
        let type: Special
        let start, end: Double
        var clean = true
        var safeUntil = 0.0
        var waves: [Wave] = []
    }

    private struct Rotation: Codable {
        var active: Encounter?
        var due = Double.random(in: 303...318)
        var perfectUntil = 0.0
        var draining = false

        mutating func begin(at time: Double) {
            let pool = Special.allCases.filter { $0.unlock <= time }
            guard let type = pool.randomElement() else { return }
            let start = time + 1.5
            active = Encounter(type: type, start: start, end: start + .random(in: 20...40))
            draining = false
        }

        mutating func finish(at time: Double) {
            if active?.clean == true { perfectUntil = time + 2 }
            active = nil
            due = time + .random(in: 60...100)
        }
    }

    private var rotation = Rotation()

    // Only enter from normal play. Let existing shots cross before the warning.
    private func advanceEncounter(to time: Double) {
        if let event = rotation.active {
            guard time >= event.end else { return }
            if event.clean {
                onAchievement?(.cleanSweep)
                powers.encounterBonus = Int(200 * powers.multiplier(time))
                score.points += Double(powers.encounterBonus)
                sound(.celebration)
                milestone.notificationOccurred(.success)
            }
            clearShots()
            rotation.finish(at: time)
            if practice != nil {
                music.quiet(0.5)
                phase = .over
                onGameOver?()
                onPracticeEnd?(event.clean ? .perfect : GameplayNotice(.mode, "Test complete", "checkmark"))
                updateScoreDisplay()
                return
            }
            pacing.stage = .breather
            breatherUntil = event.clean ? 0 : time + 1.5
            pacing.endsAt = time + 7
            nextLaunchTime = time + 2
        } else if time >= rotation.due && pacing.stage == .normal && powers.active != .black {
            rotation.draining = true
            pacing.endsAt = time + 10
            guard shots.isEmpty, phase == .flying else { return }
            rotation.begin(at: time)
            if let event = rotation.active {
                sound(.warning)
                pacing.endsAt = event.end + 1
                nextLaunchTime = event.start
            }
        }
    }

    // Sample the bank on the physics clock. Use the same
    // offsets for movement, clearance checks and mid-turn checkpoints.
    private struct BankedTurn: Codable {
        let start: CGFloat
        var offsets: [CGPoint]
        var exitVelocity: CGVector

        var end: CGFloat { start + CGFloat(offsets.count - 1) * Flight.dt }

        func offset(at age: CGFloat) -> CGPoint {
            if age >= end {
                let last = offsets[offsets.count - 1]
                return CGPoint(x: last.x + exitVelocity.dx * (age - end),
                               y: last.y + exitVelocity.dy * (age - end))
            }
            let index = Int(((age - start) / Flight.dt).rounded())
            return offsets[max(0, min(index, offsets.count - 1))]
        }

        // Store the unboosted path so a dive can start or end mid-bank.
        static func velocity(at heading: CGFloat, baseSpeed: CGFloat) -> CGVector {
            CGVector(dx: baseSpeed * cos(heading), dy: baseSpeed * sin(heading))
        }

        init(age: CGFloat, velocity: CGVector, baseSpeed: CGFloat, from p: CGPoint, to target: CGPoint,
             isEagle: Bool = true) {
            start = age
            let heading = atan2(velocity.dy, velocity.dx)
            let dx = target.x - p.x, dy = target.y - p.y
            let delta = atan2(dy, dx) - heading
            var sweep = atan2(sin(delta), cos(delta))
            let duration = isEagle ? 0.36 + 0.50 * abs(sweep) / .pi : 0.28 + 0.30 * abs(sweep) / .pi
            let steps = Int((duration / Flight.dt).rounded())
            var path = [CGPoint.zero]
            // Compensate for travel during the bank, using only the balloon
            // position captured at the scheduled correction.
            for pass in 0...3 {
                path.removeAll(keepingCapacity: true)
                var point = CGPoint.zero
                path.append(point)
                for i in 0..<steps {
                    let t = (CGFloat(i) + 0.5) / CGFloat(steps)
                    let angle = heading + sweep * t * t * (3 - 2 * t)
                    let v = Self.velocity(at: angle, baseSpeed: baseSpeed)
                    point.x += v.dx * Flight.dt
                    point.y += v.dy * Flight.dt
                    path.append(point)
                }
                // A nearby target can be inside the turn. Avoid looping to
                // compensate for a point already crossed during the bank.
                if pass == 3 || hypot(dx, dy) < baseSpeed * duration { break }
                let error = atan2(dy - point.y, dx - point.x) - (heading + sweep)
                let correction = atan2(sin(error), cos(error))
                // Never chase a target around an entire loop or reverse the bank.
                if isEagle {
                    let direction: CGFloat = sweep < 0 ? -1 : 1
                    sweep = direction * min(.pi, max(0, direction * (sweep + correction)))
                } else {
                    sweep += correction
                }
            }
            offsets = path
            exitVelocity = Self.velocity(at: heading + sweep, baseSpeed: baseSpeed)
        }
    }

    private struct Guidance: Codable {
        var bank: BankedTurn?
        var velocity: CGVector
        var nextTurn: Double = 1
        var batTurned: Bool?
        var eagleDiving: Bool?
        static let diveSlope = tan(CGFloat.pi / 9)
        var speedFactor: CGFloat { eagleDiving == true ? 1.10 * 1.05 : 1 }

        func shouldDive(from p: CGPoint, toward target: CGPoint, age: CGFloat) -> Bool {
            let drop = p.y - target.y
            guard drop > 0, abs(target.x - p.x) <= drop * Self.diveSlope else { return false }
            var v = velocity
            if let bank {
                let a = bank.offset(at: age), b = bank.offset(at: age + Flight.dt)
                v = CGVector(dx: b.x - a.x, dy: b.y - a.y)
            }
            return v.dy < 0 && abs(v.dx) <= -v.dy * Self.diveSlope
        }
        var trail: [CGPoint] = []
        var nextSample = 0.0
    }

    private func launchSpecial(_ event: Encounter, at time: Double) {
        let type = event.type
        guard time >= nextLaunchTime, time < event.end - 0.8, shots.count < type.limit else { return }
        nextLaunchTime = time + 0.2
        let distance = size.width + 80
        let speed = type.speed(width: size.width)
        let node = makeShot(type.base, colorIndex: 0, special: type)
        let target = flight.point
        for region in LaunchRegion.all.shuffled() {
            if (type == .loop || type == .homing) && !region.allows(type.base) { continue }
            if type == .eagle && region.band == 0 { continue }
            let y = size.height * (CGFloat(region.band) + .random(in: 0.2...0.8)) / 3
            let origin = CGPoint(x: region.left ? -40 : size.width + 40, y: y)
            let dx = abs(target.x - origin.x)
            // A close eagle can pass the balloon before its one-second
            // correction. Keep that first leg level and clear of the player.
            let flyby = type == .eagle && dx <= speed + 54
            if flyby {
                guard abs(target.y - y) >= 90 else { continue }
            } else if dx <= min(170, distance * 0.4) { continue }
            let span = region.left ? distance : -distance
            let slope = flyby ? 0 : max(-1.6, min(1.6, (target.y - y) / dx))
            // Check the plane's actual height at the edge, including its initial lift.
            let aim = Kind.plane.timeFraction(for: dx / distance)
            let travel = (target.y - y - Kind.plane.rise(aim)) * distance / dx
            let entryY = type == .loop
                ? y + travel * 40 / distance + Kind.plane.rise(Kind.plane.timeFraction(for: 40 / distance))
                : y + 40 * slope
            let entry = CGPoint(x: region.left ? 0 : size.width, y: entryY)
            guard LaunchRegion(entry: entry, height: size.height) == region,
                  !shots.contains(where: { LaunchRegion(entry: $0.entry, height: size.height) == region }) else { continue }
            node.position = origin
            node.xScale = type == .drone || region.left ? 1 : -1
            node.zPosition = 2
            let duration = distance * hypot(1, slope) / speed
            var shot = Shot(kind: type.base, node: node, color: 0, target: target, entry: entry,
                            origin: origin, span: span, duration: type == .loop ? duration : event.end - time,
                            flipStart: nil)
            if type == .loop {
                shot.verticalTravel = travel
                let latest = min(1.05, duration * Shot.fastFlightFraction - Shot.flipDuration)
                let earliest = min(0.5, 0.5 * 390 / size.width)
                guard latest >= earliest else { continue }
                let start = CGFloat.random(in: earliest...latest)
                shot.flipStart = start
                // Leave room for the full manoeuvre, including the backwards leg.
                let fits = (0...32).allSatisfy { step in
                    let age = start + Shot.flipDuration * CGFloat(step) / 32
                    let point = shot.position(at: age)
                    return point.x >= 12 && point.x <= size.width - 12 &&
                        point.y >= 12 && point.y <= size.height - 12
                }
                guard fits else { continue }
            } else {
                var v = CGVector(dx: span / duration, dy: slope * distance / duration)
                if type == .eagle {
                    v = BankedTurn.velocity(at: atan2(v.dy, v.dx), baseSpeed: speed)
                    poseEagle(node, age: 0, velocity: v)
                }
                shot.guidance = Guidance(velocity: v, nextTurn: type == .homing ? 0.45 : 1)
            }
            guard hasClearPath(shot) else { continue }
            addChild(node)
            shots.append(shot)
            nextLaunchTime = time + 1.5
            return
        }
    }

    private func steerDrone(_ shot: Shot, guide: inout Guidance) {
        // Interpolate the 500 ms delayed path between 20 Hz samples. Until
        // the history fills, approach the original launch target and brake.
        let interval: CGFloat = 0.05
        let sampleCount = Int((0.5 / interval).rounded()) + 1
        if shot.age + 1e-8 >= guide.nextSample {
            guide.trail.append(flight.point)
            guide.nextSample += interval
        }
        // Trim longer histories from rounds saved with the old delay.
        if guide.trail.count > sampleCount {
            guide.trail.removeFirst(guide.trail.count - sampleCount)
        }
        var target = shot.target
        if guide.trail.count == sampleCount {
            let a = guide.trail[0], b = guide.trail[1]
            let t = min(1, max(0, 1 + (shot.age - guide.nextSample) / interval))
            target = CGPoint(x: a.x + t * (b.x - a.x), y: a.y + t * (b.y - a.y))
        }

        // A critically damped approach near the target avoids hunting around
        // a hover point. Limit acceleration on larger changes of direction.
        let p = shot.node.position
        let dx = min(size.width - 28, max(28, target.x)) - p.x
        let dy = min(size.height - 18, max(18, target.y)) - p.y
        // Preserve the tracking delay and acceleration profile on wider screens.
        let topSpeed = Special.drone.speed(width: size.width)
        let accelerationScale = topSpeed / Special.drone.speed(width: 390)
        let gain = min(5, topSpeed / max(0.001, hypot(dx, dy)))
        let changeX = gain * dx - guide.velocity.dx
        let changeY = gain * dy - guide.velocity.dy
        let response = min(20, 1250 * accelerationScale / max(0.001, hypot(changeX, changeY))) * Flight.dt
        guide.velocity.dx += changeX * response
        guide.velocity.dy += changeY * response

        // Brake at the edges instead of bouncing when a target moves away.
        let margin: CGFloat = 18
        func bounded(_ speed: CGFloat, at position: CGFloat, extent: CGFloat) -> CGFloat {
            let room = speed > 0 ? extent - margin - position : position - margin
            let limit = min(topSpeed, max(0, room) * 8)
            return min(limit, max(-limit, speed))
        }
        guide.velocity.dx = bounded(guide.velocity.dx, at: p.x, extent: size.width)
        guide.velocity.dy = bounded(guide.velocity.dy, at: p.y, extent: size.height)
    }

    // Recheck the remaining paths after steering. Keep the current course if
    // turning would cross another projectile's protected space.
    private func steer(_ shot: inout Shot, type: Special) {
        guard var guide = shot.guidance else { return }
        if type == .drone {
            steerDrone(shot, guide: &guide)
            shot.guidance = guide
            return
        }
        let p = shot.node.position
        let speed = hypot(guide.velocity.dx, guide.velocity.dy)
        let target = flight.point
        if let bank = guide.bank, shot.age >= bank.end { guide.bank = nil }
        if type == .eagle {
            if guide.nextTurn == 1 && shot.age >= guide.nextTurn {
                let original = guide.velocity
                let bank = BankedTurn(age: shot.age, velocity: guide.velocity,
                                     baseSpeed: type.speed(width: size.width), from: p, to: target)
                guide.bank = bank
                guide.velocity = bank.exitVelocity
                shot.guidance = guide
                if !hasClearPath(shot) {
                    guide.bank = nil
                    guide.velocity = original
                }
                guide.nextTurn = shot.duration + 1
            }
            let diving = guide.shouldDive(from: p, toward: target, age: shot.age)
            if diving && guide.eagleDiving != true {
                guide.eagleDiving = true
                shot.guidance = guide
                if !hasClearPath(shot) { guide.eagleDiving = false }
            } else {
                guide.eagleDiving = diving
            }
            shot.guidance = guide
            return
        }
        if type == .bat {
            // Existing checkpoints use nextTurn as the bat's wave timer.
            if shot.age >= guide.nextTurn {
                guide.nextTurn += emitWave(from: shot) ? 2.3 : 0.2
            }
            if guide.batTurned != true && speed > 0 {
                // Give the player room to dodge the return pass. Turn sooner
                // when the original target was close to the edge.
                let v = guide.velocity
                let beyond = ((p.x - shot.target.x) * v.dx + (p.y - shot.target.y) * v.dy) / speed
                let ahead = CGPoint(x: p.x + v.dx * 0.45, y: p.y + v.dy * 0.45)
                let field = CGRect(origin: .zero, size: size)
                if field.contains(p) && (beyond >= 65 || !field.contains(ahead)) {
                    let turn = BankedTurn(age: shot.age, velocity: v, baseSpeed: speed,
                                          from: p, to: target, isEagle: false)
                    var redirected = guide
                    redirected.bank = turn
                    redirected.velocity = turn.exitVelocity
                    redirected.batTurned = true
                    shot.guidance = redirected
                    if hasClearPath(shot) { guide = redirected }
                }
            }
        } else if type == .homing && shot.age >= guide.nextTurn {
            let old = guide.velocity
            let angle = atan2(old.dy, old.dx)
            let delta = atan2(target.y - p.y, target.x - p.x) - angle
            let turn = max(-0.12, min(0.12, atan2(sin(delta), cos(delta))))
            guide.velocity = CGVector(dx: cos(angle + turn) * speed, dy: sin(angle + turn) * speed)
            shot.guidance = guide
            if !hasClearPath(shot) { guide.velocity = old }
            guide.nextTurn = shot.age < 1.7 ? guide.nextTurn + 0.1 : shot.duration + 1
        }
        shot.guidance = guide
    }

    private struct Wave: Codable {
        var center: CGPoint
        let angle: CGFloat
        static let start: CGFloat = 65 // Keep the first arc clear of the bat.
        static let reach: CGFloat = 320 * 0.90
        var radius: CGFloat = Wave.start
        static let sizeScale: CGFloat = 0.85
        // Narrow the arc while keeping its leading edge on the collision radius.
        static let halfAngle: CGFloat = asin(sin(CGFloat(0.56)) * sizeScale)
        var didPush: Bool?
    }
    private var waveNodes: [SKShapeNode] = []

    private func drawWave(_ wave: Wave) {
        // A single pulse has three concentric fronts and one physical impact.
        let path = UIBezierPath()
        for gap: CGFloat in [40, 20, 0] {
            let radius = 100 - gap * Wave.sizeScale
            let arc = UIBezierPath(arcCenter: .zero, radius: radius,
                                   startAngle: -Wave.halfAngle, endAngle: Wave.halfAngle, clockwise: true)
            path.append(arc)
        }
        let node = SKShapeNode(path: path.cgPath)
        node.strokeColor = .white.withAlphaComponent(0.75)
        node.lineCap = .round
        node.zPosition = -0.5
        node.position = wave.center
        node.zRotation = wave.angle
        updateWave(node, radius: wave.radius)
        addChild(node)
        waveNodes.append(node)
    }

    private func updateWave(_ node: SKShapeNode, radius: CGFloat) {
        let scale = radius / 100
        node.setScale(scale)
        node.lineWidth = (3.5 * 1.20) / scale
        node.alpha = min(1, max(0, (Wave.reach - radius) / (Wave.reach - Wave.start)))
    }

    private func emitWave(from bat: Shot) -> Bool {
        let p = bat.node.position
        let dx = flight.point.x - p.x, dy = flight.point.y - p.y
        let distance = hypot(dx, dy)
        let bounds = CGRect(origin: .zero, size: size)
        guard distance > 105, bounds.contains(p) else { return false }

        // Aim through the balloon's sector at a bat beyond it. Wait for a
        // better alignment instead of redirecting the push after launch.
        var bestProjection = distance * cos(Wave.halfAngle)
        var angle: CGFloat?
        for partner in shots where partner.node !== bat.node {
            let q = partner.node.position
            guard bounds.contains(q) else { continue }
            let x = q.x - p.x, y = q.y - p.y
            let length = hypot(x, y)
            guard length > distance else { continue }
            let projection = (dx * x + dy * y) / length
            if projection > bestProjection {
                bestProjection = projection
                angle = atan2(y, x)
            }
        }
        guard let angle else { return false }
        let wave = Wave(center: p, angle: angle)
        rotation.active?.waves.append(wave)
        drawWave(wave)
        return true
    }

    private func pushAlongWave(_ wave: Wave) {
        // Use the rendered heading even if the target has moved or the
        // balloon was travelling across the wave when it made contact.
        let speed: CGFloat = 115 * 1.20
        let velocity = CGVector(dx: speed * cos(wave.angle), dy: speed * sin(wave.angle))
        var pushed = flight
        pushed.velocity = velocity
        for tick in 1...54 {
            if !pushed.step(size) || shots.contains(where: {
                let p = $0.position(at: $0.age + CGFloat(tick) * Flight.dt)
                return hypot(p.x - pushed.point.x, p.y - pushed.point.y) < 54
            }) { return }
        }
        flight.velocity = velocity
    }

    private func advanceWaves() {
        guard !waveNodes.isEmpty, var event = rotation.active else { return }
        for i in waveNodes.indices.reversed() {
            event.waves[i].radius += 220 * Flight.dt
            let wave = event.waves[i]
            updateWave(waveNodes[i], radius: wave.radius)
            let dx = flight.point.x - wave.center.x, dy = flight.point.y - wave.center.y
            let distance = hypot(dx, dy)
            let x = cos(wave.angle), y = sin(wave.angle)
            let hit = abs(distance - wave.radius) < 33 && dx * x + dy * y > distance * cos(Wave.halfAngle)
            if hit && wave.didPush != true {
                event.waves[i].didPush = true
                if powers.active != .black { pushAlongWave(wave) }
            }
            if wave.radius >= Wave.reach {
                event.waves.remove(at: i)
                waveNodes.remove(at: i).removeFromParent()
            }
        }
        rotation.active = event
    }


    private enum PassAward: String, Codable {
        case dodge, nearMiss, suppressed
    }

    private struct Shot {
        let kind: Kind
        let node: SKNode
        let color: Int
        let target: CGPoint
        let entry: CGPoint
        let origin: CGPoint
        let span: CGFloat
        let duration: CGFloat
        var flipStart: CGFloat?
        var guidance: Guidance?
        var age: CGFloat = 0
        var nearMiss = false
        var dodged = false
        var awarded: PassAward?
        var verticalTravel: CGFloat = 0

        func displacement(_ u: CGFloat) -> CGFloat {
            verticalTravel * kind.progress(u) + kind.rise(u)
        }

        func position(at time: CGFloat) -> CGPoint {
            if let guidance {
                if let bank = guidance.bank {
                    let a = bank.offset(at: age), b = bank.offset(at: time)
                    return CGPoint(x: node.position.x + (b.x - a.x) * guidance.speedFactor,
                                   y: node.position.y + (b.y - a.y) * guidance.speedFactor)
                }
                let dt = (time - age) * guidance.speedFactor
                return CGPoint(x: node.position.x + guidance.velocity.dx * dt,
                               y: node.position.y + guidance.velocity.dy * dt)
            }
            let u = min(1, time / duration)
            let offset = flipOffset(at: time)
            return CGPoint(x: origin.x + span * kind.progress(u) + offset.x,
                           y: origin.y + displacement(u) + offset.y)
        }

        static let flipDuration: CGFloat = 1.1
        // At 40% of flight time the glide curve still runs at 110% of mean speed.
        static let fastFlightFraction: CGFloat = 0.40
        static let flipRadius: CGFloat = 54

        // Normalized time, turns completed, and turn rate. Slopes keep the
        // climb and dive continuous where the loop meets the ordinary glide.
        private static let flipPhases: [(time: CGFloat, turns: CGFloat, rate: CGFloat)] = [
            (0, 0, 0), (0.22, 0.22, 1.40), (0.57, 0.50, 0.80),
            (0.80, 0.83, 1.45), (1, 1, 0)
        ]

        func flipOffset(at age: CGFloat) -> CGPoint {
            guard let flipStart, age > flipStart, age < flipStart + Self.flipDuration else { return .zero }
            let time = (age - flipStart) / Self.flipDuration
            guard let index = Self.flipPhases.indices.dropFirst().first(where: {
                time <= Self.flipPhases[$0].time
            }) else { return .zero }
            let a = Self.flipPhases[index - 1], b = Self.flipPhases[index]
            let interval = b.time - a.time
            let t = (time - a.time) / interval
            let t2 = t * t, t3 = t2 * t
            let turns = (2 * t3 - 3 * t2 + 1) * a.turns + (t3 - 2 * t2 + t) * interval * a.rate
                + (-2 * t3 + 3 * t2) * b.turns + (t3 - t2) * interval * b.rate
            let angle = 2 * CGFloat.pi * turns
            let facing: CGFloat = span >= 0 ? 1 : -1
            return CGPoint(x: facing * sin(angle) * Self.flipRadius,
                           y: (1 - cos(angle)) * Self.flipRadius)
        }

        func glideRotation(at time: CGFloat) -> CGFloat {
            // The nose follows the same path used for collisions and clearance.
            let from = position(at: max(0, time - Flight.dt / 2))
            let to = position(at: min(duration, time + Flight.dt / 2))
            let facing: CGFloat = span >= 0 ? 1 : -1
            return atan2((to.y - from.y) * facing, (to.x - from.x) * facing)
        }

    }
    private var shots: [Shot] = []
    struct Pacing: Codable {
        enum Stage: String, Codable {
            case normal, anticipation, frenzy, relief, breather

            var limit: Int {
                switch self {
                case .anticipation, .relief: return 0
                case .normal: return 3
                case .frenzy: return 4
                case .breather: return 1
                }
            }

            var speed: CGFloat {
                switch self {
                case .normal, .anticipation, .relief: return 1
                case .frenzy: return 1.1
                case .breather: return 0.9
                }
            }

            var multiplier: Double {
                switch self {
                case .breather: return 0.5
                case .frenzy: return 2
                default: return 1
                }
            }

            var gap: TimeInterval {
                switch self {
                case .anticipation, .relief: return 0
                case .normal: return 1.5
                case .frenzy: return 1
                case .breather: return 2.5
                }
            }
        }

        var stage = Stage.normal
        var frenzyDuration: TimeInterval?
        var endsAt = Kind.firework.unlock + Double.random(in: 18...22)

        // Only new launches accelerate as the breather winds down.
        func recovery(at elapsed: TimeInterval) -> Double {
            guard stage == .breather else { return 0 }
            return min(1, max(0, 1 - (endsAt - elapsed) / 3))
        }

        func launchSpeed(at elapsed: TimeInterval) -> CGFloat {
            stage.speed + (Stage.normal.speed - stage.speed) * recovery(at: elapsed)
        }

        func launchGap(at elapsed: TimeInterval) -> TimeInterval {
            stage.gap + (Stage.normal.gap - stage.gap) * recovery(at: elapsed)
        }

        mutating func advance(to elapsed: TimeInterval, nextLaunch: inout TimeInterval) {
            while elapsed >= endsAt {
                let previousGap = stage.gap
                switch stage {
                case .normal:
                    stage = .anticipation
                    endsAt += 1.5
                case .anticipation:
                    stage = .frenzy
                    let duration = Double.random(in: 14...18)
                    frenzyDuration = duration
                    endsAt += duration
                case .frenzy:
                    frenzyDuration = nil
                    stage = .relief
                    endsAt += 2
                case .relief:
                    stage = .breather
                    endsAt += Double.random(in: 5...7)
                case .breather:
                    stage = .normal
                    endsAt += Double.random(in: 18...22)
                }
                // A clear interval already satisfies the next minimum gap.
                if previousGap == 0 { nextLaunch = min(nextLaunch, elapsed) }
            }
        }
    }

    private struct NearMissCombo: Codable {
        let lastMiss: TimeInterval
        let multiplier: Int
        var points: Int?
    }

    private struct RoundScore: Codable {
        // Optional for checkpoints from before the collection was introduced.
        var collectionBase: Double?
        var combo: NearMissCombo?
        var points: Double = 0
        var seconds = 0
        var cleanFrenzy = false
        var bonusUntil: TimeInterval = 0

        mutating func survive(to elapsed: TimeInterval, stage: Pacing.Stage) {
            let whole = Int(elapsed)
            guard whole > seconds else { return }
            let milestones = whole / 30 - seconds / 30
            points += Double(milestones) * 50 * stage.multiplier
            seconds = whole
        }

        func nextMultiplier(at elapsed: TimeInterval) -> Int {
            guard let combo, elapsed < combo.lastMiss + 5 else { return 1 }
            return min(3, combo.multiplier + 1)
        }

        mutating func nearMiss(at elapsed: TimeInterval, stage: Pacing.Stage, special: Special? = nil) {
            let multiplier = nextMultiplier(at: elapsed)
            combo = NearMissCombo(lastMiss: elapsed, multiplier: multiplier)
            // Credit the difference if this pass already earned the base dodge.
            if let special {
                points += special.points * Double(2 * multiplier - 1)
            } else {
                points += 40 * stage.multiplier * Double(multiplier)
            }
        }

        mutating func dodge(_ kind: Kind, stage: Pacing.Stage) {
            let base: Double
            switch kind {
            case .bird: base = 10
            case .plane: base = 20
            case .firework: base = 30
            }
            points += base * stage.multiplier
        }
    }

    enum Milestone: String, CaseIterable {
        case birdwatcher, closeCalls, tripleThreat, doublePerfect
        case firstFlight, steadyHand, hatTrick, cleanSweep, fourFigures, highFlyer

        var message: String {
            switch self {
            case .firstFlight: return "First Flight — Stayed afloat for 30 seconds!"
            case .steadyHand: return "Steady Hand — Survived 90 seconds on one life!"
            case .hatTrick: return "Thread the Needle — Reached a 3× near-miss combo!"
            case .cleanSweep: return "Clean Sweep — Finished a special encounter without a pop!"
            case .fourFigures: return "Four Figures — Scored 1,000 points in one run!"
            case .highFlyer: return "High Flyer — Survived 10 minutes in one run!"
            case .birdwatcher: return "Birdwatcher — Dodged 5 birds in one run!"
            case .closeCalls: return "Close Shave — Made 3 near misses in one run!"
            case .tripleThreat: return "Triple Threat — Dodged all 3 types on one life!"
            case .doublePerfect: return "Twice as Nice — Completed 2 perfect Frenzies in one run!"
            }
        }
    }

    private struct RunProgress: Codable {
        var birds = 0
        // Optional so checkpoints created before detailed stats still load.
        var planes: Int? = 0
        var rockets: Int? = 0
        var bestCombo: Int? = 0
        var closeCalls = 0
        var dodgedThisLife = Set<Kind>()
        var perfectFrenzies = 0
        var lifeStart: Double?
        var longestLife: Int?

        mutating func recordLife(until time: Double) {
            longestLife = max(longestLife ?? 0, Int(time - (lifeStart ?? 0)))
        }

        mutating func dodge(_ kind: Kind) -> [Milestone] {
            var earned: [Milestone] = []
            switch kind {
            case .bird:
                birds += 1
                if birds == 5 { earned.append(.birdwatcher) }
            case .plane: planes = (planes ?? 0) + 1
            case .firework: rockets = (rockets ?? 0) + 1
            }
            if dodgedThisLife.insert(kind).inserted && dodgedThisLife.count == Kind.allCases.count {
                earned.append(.tripleThreat)
            }
            return earned
        }
    }

    struct Results {
        let seconds: Int
        let points: Double
        let birds, planes, rockets, nearMisses, combo: Int
        let longestLife: Int
        let previousTime: Int
        let previousScore: Double
        var newTime: Bool { seconds > previousTime }
        var newScore: Bool { points > previousScore }

        static let timeKey = "Floatoon.bestSurvivalSeconds"
        static let scoreKey = "Floatoon.bestScore"

        func save(to defaults: UserDefaults) {
            if newTime { defaults.set(seconds, forKey: Self.timeKey) }
            if newScore { defaults.set(points, forKey: Self.scoreKey) }
        }
    }

    private var progress = RunProgress()
    private var results: Results?

    func roundStats(seconds: Int) -> Results {
        let defaults = UserDefaults.standard
        return Results(seconds: seconds, points: score.points,
                             birds: progress.birds, planes: progress.planes ?? 0,
                             rockets: progress.rockets ?? 0, nearMisses: progress.closeCalls,
                             combo: progress.bestCombo ?? 0,
                             longestLife: progress.longestLife ?? 0,
                             previousTime: defaults.integer(forKey: Results.timeKey),
                             previousScore: defaults.double(forKey: Results.scoreKey))
    }

    private func finishRound() {
        let result = roundStats(seconds: score.seconds)
        result.save(to: .standard)
        results = result
    }

    struct ScoreDisplay: Equatable {
        static let ready = ScoreDisplay(points: 0, stage: .normal, endsAt: 0,
                                        final: false, frenzyDuration: nil)
        let points: Double
        var pointsText: String { points.formatted(.number.precision(.fractionLength(0...1)).grouping(.never)) }
        let stage: Pacing.Stage
        let endsAt: TimeInterval
        let final: Bool
        let frenzyDuration: TimeInterval?
        var power: Power? = nil
        var powerEnd: Double = 0
        var powerDuration: Double = 0
        var dodgePulse = 0
        var plainDodge = false

        func frenzyFill(at elapsed: TimeInterval) -> Double {
            guard !final, stage == .frenzy, let duration = frenzyDuration, duration > 0 else { return 0 }
            return min(1, max(0, (endsAt - elapsed) / duration))
        }
    }

    var onScore: ((ScoreDisplay) -> Void)?
    private var lastDisplay: ScoreDisplay?
    private var dodgePulse = 0
    private var plainDodge = false
    private var nearMissUntil: TimeInterval { score.combo.map { $0.lastMiss + 1.43 } ?? 0 }
    private var score = RoundScore()
    private var pacing = Pacing()

    private func cancelFrenzy(at elapsed: TimeInterval) {
        guard pacing.stage == .frenzy else { return }
        score.cleanFrenzy = false
        score.bonusUntil = 0
        pacing.stage = .normal
        pacing.frenzyDuration = nil
        pacing.endsAt = elapsed + Double.random(in: 18...22)
        nextLaunchTime = elapsed + pacing.stage.gap
    }

    private func advanceRound(to elapsed: TimeInterval) {
        advanceEncounter(to: elapsed)
        while elapsed >= pacing.endsAt {
            // An older checkpoint or a slow frame can leave a shot in transit.
            // Start the clear interval only after the last projectile has left.
            if !shots.isEmpty && (pacing.stage == .normal || pacing.stage == .frenzy) {
                pacing.endsAt = elapsed + 0.1
                break
            }
            let boundary = pacing.endsAt
            awardSurvival(to: boundary)
            if pacing.stage == .frenzy && score.cleanFrenzy {
                progress.perfectFrenzies += 1
                if progress.perfectFrenzies == 2 { onAchievement?(.doublePerfect) }
                powers.frenzyBonus = Int(250 * powers.multiplier(boundary))
                score.points += Double(powers.frenzyBonus)
                sound(.perfectFrenzy)
                milestone.notificationOccurred(.success)
                score.bonusUntil = boundary + 2
            }
            pacing.advance(to: boundary, nextLaunch: &nextLaunchTime)
            if pacing.stage == .anticipation {
                sound(.frenzy)
                milestone.notificationOccurred(.warning)
            }
            if pacing.stage == .breather { breatherUntil = boundary + 1.5 }
            score.cleanFrenzy = pacing.stage == .frenzy
        }
        awardSurvival(to: elapsed)
    }

    private var nextLaunchTime: TimeInterval = 0
    private var cooldown: [Kind: TimeInterval] = [:]
    var elapsedTime: () -> TimeInterval = { 0 }
    // Keep speech support dormant. Touch play never starts the audio engine.
    private let captureAudioEngine = AVAudioEngine()
    private let speechRecognizer = SFSpeechRecognizer(locale: Locale.current)
    private var recognitionRequest: SFSpeechAudioBufferRecognitionRequest?
    private var recognitionTask: SFSpeechRecognitionTask?

    private struct Flight: Codable {
        static let tapSpeed: CGFloat = 300
        static let dt: CGFloat = 1 / 120
        static let rx: CGFloat = 32
        static let ry: CGFloat = 39
        var point: CGPoint
        var velocity = CGVector.zero

        mutating func tap(offset: CGPoint) {
            let length = hypot(offset.x, offset.y)
            velocity = length < 2 ? CGVector(dx: 0, dy: Self.tapSpeed) :
                CGVector(dx: -Self.tapSpeed * offset.x / length, dy: -Self.tapSpeed * offset.y / length)
        }

        mutating func bounceFromBottom() {
            point.y = Self.ry
            velocity.dy = Self.tapSpeed * 0.65
        }

        // Both the real balloon and the launch prediction use this same step.
        mutating func step(_ bounds: CGSize, feather: Bool = false) -> Bool {
            let dt = Self.dt
            velocity.dx *= exp(-1.65 * dt)
            let drift: CGFloat = feather ? -16 : -32
            velocity.dy = drift + (velocity.dy - drift) * exp(-1.65 * dt)
            point.x += velocity.dx * dt
            point.y += velocity.dy * dt
            if point.x <= Self.rx || point.x >= bounds.width - Self.rx {
                point.x = min(bounds.width - Self.rx, max(Self.rx, point.x))
                velocity.dx *= -0.84
            }
            if point.y >= bounds.height - Self.ry {
                point.y = bounds.height - Self.ry
                velocity.dy = -abs(velocity.dy) * 0.8
            }
            return point.y > Self.ry
        }
    }
    private var flight = Flight(point: .zero)

    // Persist game data only. Rebuild SpriteKit nodes and actions on launch.
    private struct SavedShot: Codable {
        let kind: Kind
        let color: Int
        let target, entry, origin, position: CGPoint
        let rotation, span, duration, age: CGFloat
        let flipStart: CGFloat?
        let nearMiss: Bool?
        let dodged: Bool?
        let awarded: PassAward?
        let guidance: Guidance?
        let verticalTravel: CGFloat?
    }

    private struct SavedCloud: Codable {
        var position: CGPoint
        let xScale, yScale, alpha, speed: CGFloat
    }

    enum Power: String, Codable, CaseIterable {
        case shield = "Bubble shield", freeze = "Freeze", heart = "Extra life"
        case black = "Invincible", feather = "Feather", double = "Double points"

        // Keep the stored raw values compatible with saved rounds.
        var title: String {
            switch self {
            case .shield: return "Shields Up!"
            case .freeze: return "Mr. Freeze"
            case .heart: return "Back from the Dead"
            case .black: return "Explosive Touch"
            case .feather: return "Feather Touch"
            case .double: return "Seeing Double"
            }
        }

        var introKey: String { "Floatoon.powerIntro." + rawValue }
        var isTimed: Bool { self != .heart && self != .shield }

        var explanation: String {
            switch self {
            case .shield: return "Block one projectile hit or one bounce off the bottom without losing a life. The shield lasts until you use it."
            case .freeze: return "Projectiles move at half speed. Your balloon still moves at full speed."
            case .heart: return "Get one life back immediately, up to three lives."
            case .black: return "Your black balloon bounces off the bottom. Steer into projectiles to blow them up."
            case .feather: return "Your balloon drifts down at half speed, giving you more time between taps."
            case .double: return "Double your points, including near misses and survival rewards. During frenzy, that’s 4× normal points."
            }
        }

        func iconColor(dark: Bool) -> UIColor {
            if !dark {
                switch self {
                case .heart: return FloatoonArt.ui(0xB43849)
                case .freeze: return FloatoonArt.ui(0x166799)
                case .feather: return FloatoonArt.ui(0x386836)
                default: return tint
                }
            }
            switch self {
            case .shield: return FloatoonArt.ui(0xB6BCFF)
            case .freeze: return FloatoonArt.ui(0x81DAFF)
            case .heart: return FloatoonArt.ui(0xFF9395)
            case .black: return tint
            case .feather: return FloatoonArt.ui(0xAFE396)
            case .double: return FloatoonArt.ui(0xFFCF83)
            }
        }

        // A custom template keeps the same silhouette in SpriteKit and SwiftUI.
        static let plume = UIGraphicsImageRenderer(size: CGSize(width: 40, height: 40)).image { context in
            let path = UIBezierPath()
            path.move(to: CGPoint(x: 7, y: 32))
            path.addCurve(to: CGPoint(x: 37, y: 3), controlPoint1: CGPoint(x: 6, y: 14), controlPoint2: CGPoint(x: 22, y: 1))
            for (x,y) in [(36,13),(28,17),(35,16),(32,22),(23,25),(30,25)] {
                path.addLine(to: CGPoint(x: x, y: y))
            }
            path.addQuadCurve(to: CGPoint(x: 7, y: 32), controlPoint: CGPoint(x: 23, y: 34))
            path.close()
            path.fill()
            let shaft = UIBezierPath()
            shaft.move(to: CGPoint(x: 3, y: 37))
            shaft.addQuadCurve(to: CGPoint(x: 30, y: 9), controlPoint: CGPoint(x: 16, y: 20))
            shaft.lineCapStyle = .round
            shaft.lineWidth = 6
            context.cgContext.setBlendMode(.clear)
            shaft.stroke()
            context.cgContext.setBlendMode(.normal)
            shaft.lineWidth = 2.7
            shaft.stroke()
        }.withRenderingMode(.alwaysTemplate)

        static let borderDelay = 1.5
        var legacyDuration: Double {
            switch self {
            case .freeze, .black: return 5
            case .feather: return 8
            case .double: return 10
            default: return 0
            }
        }
        var symbol: String {
            switch self {
            case .shield: return "shield.fill"
            case .freeze: return "snowflake"
            case .heart: return "heart.fill"
            case .black: return "balloon.fill"
            case .feather: return "feather"
            case .double: return "2.circle.fill"
            }
        }
        var tint: UIColor {
            switch self {
            case .shield: return FloatoonArt.ui(0x5262AC)
            case .freeze: return FloatoonArt.ui(0x237DB7)
            case .heart: return FloatoonArt.coral(false)
            case .black: return FloatoonArt.ui(0x161722)
            case .feather: return FloatoonArt.ui(0x527949)
            case .double: return FloatoonArt.ui(0xA55A19)
            }
        }
    }

    private struct Powers: Codable {
        var next = Double.random(in: 30...60)
        var pickup: Power?
        var pickupDuration: Double?
        var explosion: NearMissCombo?
        static let fallTime = 15.0
        static let starRadius: CGFloat = 14.85
        var fallAge: Double?
        var born = 0.0
        var anchor = CGPoint.zero
        var shield = false
        var active: Power?
        var duration: Double? // Older saves only recorded the expiration time.
        var activeDuration: Double { duration ?? active?.legacyDuration ?? 0 }
        var until = 0.0
        var last: Power?
        var noticeUntil = 0.0
        var encounterBonus = 200
        var frenzyBonus = 250

        func multiplier(_ time: Double) -> Double {
            active == .double && time < until ? 2 : 1
        }
    }
    private var powers = Powers()
    private var token: SKSpriteNode?
    private var freezeSkip = false
    private lazy var blackTexture = SKTexture(image: BalloonStyle.red.image(false, black: true))

    var onPowerIntro: ((Power, Int?) -> Void)?

    private func pickupTexture(_ item: Power) -> SKTexture {
        let image = UIGraphicsImageRenderer(size: CGSize(width: 54, height: 54)).image { _ in
            let center = CGPoint(x: 27, y: 28.5)
            let star = UIBezierPath()
            for i in 0..<10 {
                let angle = CGFloat(i) * .pi / 5 - .pi / 2
                let radius: CGFloat = i.isMultiple(of: 2) ? 24 : 14.5
                let point = CGPoint(x: center.x + cos(angle) * radius, y: center.y + sin(angle) * radius)
                if i == 0 { star.move(to: point) } else { star.addLine(to: point) }
            }
            star.close()
            star.lineJoinStyle = .round
            (darkAppearance ? FloatoonArt.boostOrange : FloatoonArt.ui(0xA34B16)).setStroke()
            star.lineWidth = 7
            star.stroke()
            FloatoonArt.boostOrange.setFill()
            star.fill()
            FloatoonArt.boostOrange.setStroke()
            star.lineWidth = 4
            star.stroke()

            if item == .double {
                let label = "2×" as NSString
                let base = UIFont.systemFont(ofSize: 17, weight: .heavy)
                let font = UIFont(descriptor: base.fontDescriptor.withDesign(.rounded) ?? base.fontDescriptor, size: 17)
                let attributes: [NSAttributedString.Key: Any] = [
                    .font: font, .foregroundColor: FloatoonArt.ui(0x70390E)
                ]
                let size = label.size(withAttributes: attributes)
                label.draw(at: CGPoint(x: center.x - size.width / 2, y: center.y - size.height / 2), withAttributes: attributes)
                return
            }
            let config = UIImage.SymbolConfiguration(pointSize: 24, weight: .bold)
            guard let icon = item == .feather ? Power.plume : UIImage(systemName: item.symbol, withConfiguration: config) else { return }
            let scale: CGFloat = (item == .feather ? 25 : 22) / max(icon.size.width, icon.size.height)
            let w = icon.size.width * scale, h = icon.size.height * scale
            let box = CGRect(x: center.x - w/2, y: center.y - h/2, width: w, height: h)
            icon.withTintColor(item.iconColor(dark: false), renderingMode: .alwaysOriginal).draw(in: box)
        }
        return SKTexture(image: image)
    }

    private func showPickup(_ item: Power) {
        let sprite = SKSpriteNode(texture: pickupTexture(item))
        sprite.size = CGSize(width: 2 * Powers.starRadius, height: 2 * Powers.starRadius)
        sprite.zPosition = -0.6
        addChild(sprite)
        token = sprite
    }

    private func removePickup() {
        powers.pickupDuration = nil
        powers.pickup = nil
        token?.removeFromParent()
        token = nil
    }

    private func updatePowers(at time: Double, delta: Double = 0) {
        if powers.active != nil && time >= powers.until {
            powers.active = nil
            refreshBalloon()
        }
        guard !testing, rotation.active == nil, !rotation.draining,
              pacing.stage == .normal || pacing.stage == .frenzy else {
            removePickup()
            return
        }
        if powers.pickup == .heart && lives.count == 3 { removePickup() }
        if time >= powers.next && powers.pickup == nil && phase == .flying &&
            pacing.endsAt - time > Powers.fallTime + 0.25 {
            let options = Power.allCases.filter {
                ($0 != .heart || lives.count < 3) && ($0 != .shield || !powers.shield) && $0 != powers.last
            }
            powers.pickup = options.randomElement()
            powers.born = time
            powers.next = time + .random(in: 30...60)
            powers.fallAge = 0
            // Pick a different third of the sky each time, then vary the entry within it.
            let previous = Int(powers.anchor.x * 3)
            let lane = powers.anchor == .zero ? Int.random(in: 0...2) : (previous + Int.random(in: 1...2)) % 3
            let x = (CGFloat(lane) + CGFloat.random(in: 0.22...0.78)) / 3
            powers.anchor = CGPoint(x: x, y: 1)
        }
        guard let item = powers.pickup else { return }
        if item.isTimed && powers.pickupDuration == nil {
            powers.pickupDuration = Double(Int.random(in: 20...40))
        }
        // Use frame time for motion between timer ticks. Save the age for paused rounds.
        let age = (powers.fallAge ?? max(0, time - powers.born)) + delta
        powers.fallAge = age
        guard age < Powers.fallTime else { removePickup(); return }
        if token == nil { showPickup(item) }
        let radius = Powers.starRadius
        let sway = min(18, size.width * 0.05) * sin(age * 1.45 + powers.anchor.x * 6)
        let x = min(size.width - radius, max(radius, powers.anchor.x * size.width + sway))
        let y = size.height + radius - (size.height + 2 * radius) * age / Powers.fallTime
        token?.position = CGPoint(x: x, y: y)
    }

    private func collectPower(at time: Double) {
        guard let item = powers.pickup, (item != .heart || lives.count < 3), let point = token?.position,
              hypot((point.x-flight.point.x)/(Flight.rx + Powers.starRadius),
                    (point.y-flight.point.y)/(Flight.ry + Powers.starRadius)) <= 1 else { return }
        let duration = powers.pickupDuration
        removePickup()
        activate(item, at: time, duration: duration)
    }

    private func activate(_ item: Power, at time: Double, duration planned: Double? = nil) {
        sound(.pickup)
        powers.last = item
        powers.noticeUntil = time + 1.15
        switch item {
        case .heart: addLife()
        case .shield: powers.shield = true
        default:
            powers.explosion = nil
            powers.active = item
            let duration = planned ?? Double(Int.random(in: 20...40))
            powers.duration = duration
            powers.until = time + duration
            powers.next = max(powers.next, powers.until)
        }
        refreshBalloon()
        milestone.notificationOccurred(.success)
        updateScoreDisplay()
        saveRound()
    }

    private func absorb(_ index: Int) -> Bool {
        let invincible = powers.active == .black
        guard invincible || powers.shield else { return false }
        let shot = shots.remove(at: index)
        if invincible { sound(.pop) }
        if invincible && shot.awarded != .nearMiss {
            // Use the pass scoring rules without recording a collision as a dodge.
            let special = rotation.active?.type
            var award = RoundScore()
            award.combo = [score.combo, powers.explosion].compactMap { $0 }.max { $0.lastMiss < $1.lastMiss }
            if shot.awarded == nil || shot.awarded == .suppressed {
                if let special { award.points += special.points }
                else { award.dodge(shot.kind, stage: pacing.stage) }
            }
            award.nearMiss(at: elapsedTime(), stage: pacing.stage, special: special)
            score.points += award.points
            powers.explosion = award.combo
            powers.explosion?.points = Int(award.points)
        }
        let point = shot.node.position
        shot.node.removeFromParent()
        if !invincible {
            powers.shield = false
            refreshBalloon()
        }
        let reduced = UIAccessibility.isReduceMotionEnabled
        burstRing(in: self, at: point, color: invincible ? .orange : Power.shield.tint,
                  radius: 11, delay: 0, reduced: reduced)
        guard invincible && !reduced else { return true }
        for i in 0..<10 {
            let angle = CGFloat(i) * .pi / 5
            let chip = SKShapeNode(rectOf: CGSize(width: 9, height: 5), cornerRadius: 2)
            chip.strokeColor = .clear
            chip.fillColor = FloatoonArt.ui([0xF7BD5B, 0xDB6137, 0x35374B][i % 3])
            chip.zRotation = angle
            chip.zPosition = 3
            chip.position = point
            addChild(chip)
            let distance = CGFloat.random(in: 22...52)
            let move = SKAction.moveBy(x: cos(angle)*distance, y: sin(angle)*distance, duration: 0.32)
            move.timingMode = .easeOut
            chip.run(.sequence([.group([move, .scale(to: 0, duration: 0.32)]), .removeFromParent()]))
        }
        return true
    }

    private struct Checkpoint: Codable {
        var powers: Powers? = nil
        let bounds: CGSize
        let elapsed, nextLife, nextLaunch: TimeInterval
        let pacing: Pacing?
        let score: RoundScore?
        let progress: RunProgress?
        let lifeCount, color: Int
        let flight: Flight
        let cooldown: [Kind: TimeInterval]
        let shots: [SavedShot]
        let rotation: Rotation?
        let clouds: [SavedCloud]
        var nextStormAt: TimeInterval? = nil
    }

    private static let saveURL = URL.applicationSupportDirectory.appendingPathComponent("Floatoon-round-v1.json")
    private var lastSave: TimeInterval = -1
    private var checkedForSave = false
    var onRestore: ((TimeInterval) -> Void)? {
        didSet { restoreIfReady() }
    }

    func saveRound() {
        guard !testing, checkedForSave, !lives.isEmpty, phase == .flying || phase == .popping else { return }
        let elapsed = elapsedTime()
        advanceRound(to: elapsed)
        creditCollection()
        var savedFlight = flight
        var delays = cooldown
        if phase == .popping {
            // The life has been deducted. Resume at the next balloon, not mid-burst.
            let point = flight.point.y < size.height * 0.30 ?
                CGPoint(x: size.width / 2, y: size.height * 0.61) : flight.point
            savedFlight = Flight(point: droneRespawn ?? point)
            for (i, kind) in Kind.allCases.enumerated() {
                delays[kind] = elapsed + 2.2 + Double(i) * 0.9
            }
        }
        let projectiles = shots.map { shot in
            SavedShot(kind: shot.kind, color: shot.color, target: shot.target, entry: shot.entry,
                      origin: shot.origin, position: shot.node.position, rotation: shot.node.zRotation,
                      span: shot.span, duration: shot.duration, age: shot.age, flipStart: shot.flipStart,
                      nearMiss: shot.nearMiss, dodged: shot.dodged, awarded: shot.awarded,
                      guidance: shot.guidance, verticalTravel: shot.verticalTravel)
        }
        var savedProgress = progress
        if phase == .popping { savedProgress.lifeStart = elapsed }
        let state = Checkpoint(powers: powers, bounds: playfield, elapsed: elapsed, nextLife: nextLifeAt,
                               nextLaunch: nextLaunchTime, pacing: pacing, score: score, progress: savedProgress,
                               lifeCount: lives.count, color: 0, flight: savedFlight,
                               cooldown: delays, shots: projectiles, rotation: rotation, clouds: clouds.map(\.state),
                               nextStormAt: nextStormAt)
        do {
            try FileManager.default.createDirectory(at: Self.saveURL.deletingLastPathComponent(),
                                                    withIntermediateDirectories: true)
            try JSONEncoder().encode(state).write(to: Self.saveURL, options: .atomic)
            lastSave = elapsed
        } catch { print("Could not save Floatoon round:", error) }
    }

    private func restoreIfReady() {
        guard !checkedForSave, balloon.parent != nil, let onRestore else { return }
        if let powerTest {
            guard phase == .ready else { return }
            checkedForSave = true
            if powerTest == .heart { lives.removeLast().removeFromParent() }
            launchBalloon(offset: .zero)
            nextLaunchTime = 0.5
            cooldown[.bird] = 0.5
            let planned = powerTest.isTimed ? Int.random(in: 20...40) : nil
            run(.sequence([.wait(forDuration: 0.05), .run { [weak self] in
                if !UserDefaults.standard.bool(forKey: powerTest.introKey + ".test") {
                    self?.onPowerIntro?(powerTest, planned)
                }
            }, .wait(forDuration: powerTest == .heart ? 0.8 : 0.15), .run { [weak self] in
                guard let self, phase == .flying else { return }
                activate(powerTest, at: elapsedTime(), duration: planned.map { Double($0) })
            }]))
            return
        }
        if let practice {
            guard phase == .ready else { return }
            let start = 1.5
            let event = Encounter(type: practice, start: start, end: start + .random(in: 20...40))
            rotation.active = event
            pacing.endsAt = event.end + 1
            nextLaunchTime = start
            launchBalloon(offset: .zero)
            sound(.warning)
            return
        }
        checkedForSave = true
        guard let data = try? Data(contentsOf: Self.saveURL),
              let state = try? JSONDecoder().decode(Checkpoint.self, from: data),
              (1...3).contains(state.lifeCount), palette.indices.contains(state.color),
              state.bounds.width > 0, state.bounds.height > 0,
              state.shots.allSatisfy({ palette.indices.contains($0.color) && $0.duration > 0 }) else { return }
        gameplayActive = false
        phase = .flying
        message.isHidden = true
        powers = state.powers ?? Powers(next: state.elapsed + .random(in: 30...60))
        showBalloon(at: state.flight.point)
        flight = state.flight
        while lives.count > state.lifeCount { lives.removeLast().removeFromParent() }
        progress = state.progress ?? RunProgress()
        if progress.lifeStart == nil { progress.lifeStart = state.elapsed }
        if progress.bestCombo == nil {
            progress.bestCombo = state.score?.combo?.multiplier ?? (progress.closeCalls > 0 ? 1 : 0)
        }
        rotation = state.rotation ?? Rotation()
        for wave in rotation.active?.waves ?? [] { drawWave(wave) }
        nextLifeAt = state.nextLife
        nextLaunchTime = state.nextLaunch
        pacing = state.pacing ?? Pacing()
        if pacing.stage == .frenzy && pacing.frenzyDuration == nil {
            // Migrate an old 7–9 second Frenzy without restarting it.
            let remaining = max(0, pacing.endsAt - state.elapsed)
            pacing.endsAt += remaining
            pacing.frenzyDuration = max(16, 2 * remaining)
        }
        score = state.score ?? RoundScore()
        if state.score == nil { score.survive(to: state.elapsed, stage: .normal) }
        // Previous versions kept double points active after a lost life.
        let failedFrenzy = pacing.stage == .frenzy && state.score?.cleanFrenzy == false
        if failedFrenzy { cancelFrenzy(at: state.elapsed) }
        if state.pacing == nil && state.elapsed >= Kind.firework.unlock {
            // Older checkpoints have no cycle. Give them a normal interval first.
            pacing.endsAt += state.elapsed - Kind.firework.unlock
        }
        cooldown = state.cooldown
        nextStormAt = state.nextStormAt ?? 0
        lastSave = state.elapsed
        for saved in state.shots where !failedFrenzy {
            // Older rounds can have overlapping regions or an early plane.
            guard state.elapsed >= saved.kind.unlock,
                  rotation.active != nil || LaunchRegion(entry: saved.entry, height: state.bounds.height).allows(saved.kind),
                  shots.count < 4,
                  !shots.contains(where: {
                      LaunchRegion(entry: $0.entry, height: state.bounds.height) ==
                      LaunchRegion(entry: saved.entry, height: state.bounds.height)
                  }) else { continue }
            // A breather can start with several faster projectiles still crossing.
            let duration = saved.duration
            // Discard late loops queued by older versions, but finish a loop already underway.
            let flipStart = saved.flipStart.flatMap { start -> CGFloat? in
                guard rotation.active?.type == .loop else { return nil }
                let fits = start + Shot.flipDuration <= duration * Shot.fastFlightFraction
                return fits || saved.age > start ? start : nil
            }
            let node = makeShot(saved.kind, colorIndex: saved.color, special: rotation.active?.type)
            node.position = saved.position
            node.zRotation = saved.rotation
            let facing = (rotation.active?.type == .eagle || rotation.active?.type == .bat) ? saved.span : (saved.guidance?.velocity.dx ?? saved.span)
            node.xScale = rotation.active?.type == .drone || facing >= 0 ? 1 : -1
            if rotation.active?.type == .eagle, let guide = saved.guidance {
                var v = guide.velocity
                if let bank = guide.bank {
                    let a = bank.offset(at: saved.age - Flight.dt), b = bank.offset(at: saved.age)
                    if a != b { v = CGVector(dx: b.x - a.x, dy: b.y - a.y) }
                }
                poseEagle(node, age: saved.age, velocity: v, bank: guide.bank, diving: guide.eagleDiving == true)
            }
            node.zPosition = 2
            var restored = Shot(kind: saved.kind, node: node, color: saved.color, target: saved.target,
                entry: saved.entry, origin: saved.origin, span: saved.span, duration: duration,
                flipStart: flipStart, guidance: saved.guidance, age: saved.age, nearMiss: saved.nearMiss ?? false,
                dodged: saved.dodged ?? saved.nearMiss ?? false, awarded: saved.awarded,
                verticalTravel: saved.verticalTravel ?? 0)
            if rotation.active?.type == .eagle, var guide = restored.guidance, guide.bank == nil {
                guide.velocity = BankedTurn.velocity(at: atan2(guide.velocity.dy, guide.velocity.dx),
                                                    baseSpeed: Special.eagle.speed(width: state.bounds.width))
                restored.guidance = guide
            }
            // Recalculate legacy somersault positions with the current path.
            if saved.flipStart != nil, restored.guidance == nil {
                node.position = restored.position(at: saved.age)
                node.zRotation = restored.glideRotation(at: saved.age)
            }
            guard hasClearPath(restored) else { continue }
            addChild(node)
            shots.append(restored)
        }
        for (index, state) in state.clouds.prefix(clouds.count).enumerated() {
            clouds[index] = Cloud(state: state)
        }
        playfield = state.bounds
        applyPlayfieldSize()
        drawClouds()
        positionHUD()
        updateAnnouncements(at: state.elapsed)
        updateScoreDisplay()
        updatePowers(at: state.elapsed)
        onRestore(state.elapsed)
        if let item = powers.pickup, !UserDefaults.standard.bool(forKey: item.introKey) {
            onPowerIntro?(item, powers.pickupDuration.map { Int($0) })
        }
    }

    private func applyPlayfieldSize() {
        guard size != playfield, size.width > 2 * Flight.rx, size.height > 2 * Flight.ry,
              let view, view.bounds.size == size else { return }
        let old = playfield
        playfield = size
        guard old.width > 0, old.height > 0 else { return }
        let sx = size.width / old.width, sy = size.height / old.height
        func scaled(_ p: CGPoint) -> CGPoint { CGPoint(x: p.x * sx, y: p.y * sy) }
        for index in clouds.indices {
            clouds[index].state.position = scaled(clouds[index].state.position)
        }
        drawClouds()
        guard phase == .flying else { return }
        flight.point = scaled(flight.point)
        flight.point.y = max(Flight.ry + 1, min(size.height - Flight.ry, flight.point.y))
        flight.point.x = max(Flight.rx, min(size.width - Flight.rx, flight.point.x))
        balloon.position = flight.point
        for i in waveNodes.indices {
            let center = scaled(waveNodes[i].position)
            rotation.active?.waves[i].center = center
            waveNodes[i].position = center
        }
        let previousShots = shots
        shots.removeAll(keepingCapacity: true)
        for shot in previousShots {
            let offset = shot.flipOffset(at: shot.age)
            let glideY = (shot.node.position.y - offset.y) * sy
            shot.node.position = CGPoint(x: (shot.node.position.x - offset.x) * sx + offset.x,
                                         y: glideY + offset.y)
            let u = shot.age / shot.duration
            let travel = shot.verticalTravel * sy
            let origin = CGPoint(x: shot.origin.x * sx,
                                 y: glideY - shot.kind.rise(u) - travel * shot.kind.progress(u))
            // Retain progress through the flight when folding or resizing. Scale
            // the saved bank and delayed samples too, without restarting turns.
            var guide = shot.guidance
            var timeScale: CGFloat = 1
            if var g = guide, let type = rotation.active?.type {
                let ratio = type.speed(width: size.width) / type.speed(width: old.width)
                func velocity(_ v: CGVector) -> CGVector {
                    let factor = ratio * hypot(v.dx, v.dy) / max(0.0001, hypot(v.dx * sx, v.dy * sy))
                    return CGVector(dx: v.dx * sx * factor, dy: v.dy * sy * factor)
                }
                g.velocity = velocity(g.velocity)
                g.trail = g.trail.map(scaled)
                if var bank = g.bank {
                    bank.offsets = bank.offsets.map { CGPoint(x: $0.x * ratio, y: $0.y * ratio) }
                    bank.exitVelocity = velocity(bank.exitVelocity)
                    g.bank = bank
                }
                guide = g
            } else if shot.flipStart == nil {
                let previous = shot.kind.crossingDuration(width: old.width)
                let current = shot.kind.crossingDuration(width: size.width)
                timeScale = sx * (old.width + 80) / (size.width + 80) * current / previous
            }
            let resized = Shot(kind: shot.kind, node: shot.node, color: shot.color, target: scaled(shot.target),
                        entry: scaled(shot.entry), origin: origin, span: shot.span * sx,
                        duration: shot.duration * timeScale, flipStart: shot.flipStart, guidance: guide, age: shot.age * timeScale,
                        nearMiss: shot.nearMiss, dodged: shot.dodged, awarded: shot.awarded,
                        verticalTravel: travel)
            if hasClearPath(resized) {
                shots.append(resized)
            } else {
                shot.node.removeFromParent()
            }
        }
    }

    // A fixed starting balance makes restored checkpoints idempotent.
    private func creditCollection() {
        guard !testing, score.points > 0 else { return }
        let defaults = UserDefaults.standard
        let previous = defaults.double(forKey: BalloonStyle.pointsKey)
        let total = (score.collectionBase ?? 0) + score.points
        guard total > previous else { return }
        defaults.set(total, forKey: BalloonStyle.pointsKey)
        for item in BalloonStyle.allCases where previous < Double(item.cost) && total >= Double(item.cost) {
            pendingRewards.append((GameplayNotice(.unlock, item.rawValue + " balloon", "balloon.fill", "Unlocked"), nil))
        }
    }

    private func updateScoreDisplay() {
        var display: ScoreDisplay = phase == .ready ? .ready : ScoreDisplay(
            points: score.points, stage: pacing.stage, endsAt: pacing.endsAt,
            final: lives.isEmpty,
            frenzyDuration: pacing.frenzyDuration, power: powers.active, powerEnd: powers.until,
            powerDuration: powers.activeDuration)
        display.dodgePulse = dodgePulse
        display.plainDodge = plainDodge
        guard display != lastDisplay else { return }
        if display.points != lastDisplay?.points {
            creditCollection()
            if display.points >= 1000 && (lastDisplay?.points ?? 0) < 1000 { onAchievement?(.fourFigures) }
        }
        lastDisplay = display
        onScore?(display)
    }

    // Gameplay messages sit below the balloon (0) and shots (2).
    private let announcements = SKNode()
    private let announcement = SKSpriteNode()
    private let nearMissLabel = SKSpriteNode()
    private var announcementTextures: [GameplayNotice: SKTexture] = [:]
    private var noticeAppearance: UITraitCollection?
    private var reducedTransparency = false
    private var pendingRewards: [(notice: GameplayNotice, cue: Cue?)] = []
    private var rewardTime: TimeInterval = 0
    private var lastRewardTime: TimeInterval?
    private var breatherUntil: TimeInterval = 0
    private var lastMissShown: TimeInterval?

    private func setupAnnouncements() {
        announcements.zPosition = -1
        addChild(announcements)
        for node in [announcement, nearMissLabel] {
            node.isHidden = true
            announcements.addChild(node)
        }
        positionHUD()
    }

    private func noticeTexture(_ notice: GameplayNotice) -> SKTexture? {
        let traits = view?.traitCollection ?? .current
        let opaque = UIAccessibility.isReduceTransparencyEnabled
        if traits.userInterfaceStyle != noticeAppearance?.userInterfaceStyle ||
            traits.accessibilityContrast != noticeAppearance?.accessibilityContrast ||
            traits.displayScale != noticeAppearance?.displayScale || opaque != reducedTransparency {
            announcementTextures.removeAll()
            noticeAppearance = traits
            reducedTransparency = opaque
        }
        if let texture = announcementTextures[notice] { return texture }
        let content = GameAnnouncement(notice: notice, highContrast: traits.accessibilityContrast == .high,
                                       opaque: opaque)
            .fixedSize()
            .environment(\.colorScheme, darkAppearance ? .dark : .light)
        let renderer = ImageRenderer(content: content)
        renderer.scale = view?.contentScaleFactor ?? 2
        guard let image = renderer.uiImage else { return nil }
        let texture = SKTexture(image: image)
        if announcementTextures.count >= 48 { announcementTextures.removeAll() }
        announcementTextures[notice] = texture
        return texture
    }

    // Animate on the scene clock so pausing freezes both notices and gameplay.
    private func showStartPrompt() {
        message.position.x = size.width / 2
        showAnnouncement(GameplayNotice(.prompt, "Tap the balloon to start", "hand.tap.fill"),
                         on: message, y: size.height * 0.38)
    }

    private func showAnnouncement(_ notice: GameplayNotice?, on node: SKSpriteNode,
                                  y: CGFloat = 0, refresh: Bool = false) {
        let reduced = UIAccessibility.isReduceMotionEnabled
        guard let notice, let texture = noticeTexture(notice) else {
            guard !node.isHidden, node.action(forKey: "exit") == nil else { return }
            node.removeAllActions()
            let fade = SKAction.fadeOut(withDuration: 0.28)
            fade.timingMode = .easeInEaseOut
            let slide = SKAction.moveBy(x: 0, y: -6, duration: 0.28)
            slide.timingMode = .easeInEaseOut
            node.run(.sequence([reduced ? fade : .group([fade, slide]), .hide()]), withKey: "exit")
            return
        }
        let entering = node.isHidden || node.action(forKey: "exit") != nil
        let changed = node.texture !== texture || entering || refresh
        let move = node.userData?["targetY"] as? CGFloat != y
        guard changed || move else { return }
        if changed {
            node.removeAllActions()
            node.texture = texture
            node.size = texture.size()
            node.isHidden = false
            fitAnnouncement(node)
            node.alpha = entering ? 0 : 1
            if entering {
                let fade = SKAction.fadeIn(withDuration: 0.22)
                fade.timingMode = .easeOut
                node.run(fade, withKey: "appear")
            }
            if UIAccessibility.isVoiceOverRunning && notice.kind != .prompt {
                UIAccessibility.post(notification: .announcement,
                    argument: [notice.title, notice.value].compactMap { $0 }.joined(separator: ", "))
            }
        }
        node.userData = ["targetY": y]
        if entering { node.position.y = y - 9 }
        if reduced || notice.kind == .prompt {
            node.position.y = y
        } else {
            let slide = SKAction.moveTo(y: y, duration: 0.22)
            slide.timingMode = .easeOut
            node.run(slide, withKey: "position")
        }
    }

    // The time-sensitive warning takes priority. Earned rewards keep their
    // remaining display time, and the live combo has its own single slot.
    private func updateAnnouncements(at elapsed: TimeInterval) {
        guard phase == .flying || phase == .popping, !lives.isEmpty else {
            for node in [announcement, nearMissLabel] {
                node.removeAllActions()
                node.isHidden = true
            }
            return
        }
        let delta = max(0, elapsed - (lastRewardTime ?? elapsed))
        lastRewardTime = nil
        var primary: GameplayNotice?
        if let item = powers.last, elapsed < powers.noticeUntil {
            let detail = item == powers.active ? String(Int(powers.activeDuration)) + "s" : (item == .heart ? "+1" : "1 hit")
            primary = GameplayNotice(.reward, item.title, item.symbol, detail)
        } else if pacing.stage == .anticipation {
            primary = .frenzy
        } else if let event = rotation.active, elapsed < event.start + 0.5 {
            primary = GameplayNotice(.mode, event.type.title, event.type.symbol)
        } else if elapsed < rotation.perfectUntil {
            primary = GameplayNotice(.reward, "Perfect encounter", "trophy.fill", "+" + String(powers.encounterBonus))
        } else if elapsed < score.bonusUntil && pacing.stage == .relief {
            primary = GameplayNotice(.reward, "Perfect frenzy", "trophy.fill", "+" + String(powers.frenzyBonus))
        } else if elapsed < breatherUntil && pacing.stage == .breather {
            primary = .breather
        } else if let (reward, cue) = pendingRewards.first {
            if let cue {
                sound(cue)
                pendingRewards[0].cue = nil
            }
            primary = reward
            lastRewardTime = elapsed
            rewardTime += delta
            if rewardTime >= (reward.kind == .unlock ? 2.3 : 1.65) {
                pendingRewards.removeFirst()
                rewardTime = 0
            }
        }
        showAnnouncement(primary, on: announcement)
        // Keep the familiar Frenzy vibration brief and isolated to the warning.
        let remaining = pacing.endsAt - elapsed
        let shakes = primary == .frenzy && remaining > 1.1 && gameplayActive &&
            !UIAccessibility.isReduceMotionEnabled
        announcement.position.x = shakes ? 2.5 * sin(CACurrentMediaTime() * 2 * .pi * 12) : 0
        let combo = powers.active != .black && elapsed < nearMissUntil ? score.combo : nil
        // Start on approach. Only a confirmed pass earns points and a banner.
        let approaching = powers.active != .black && elapsed >= (rotation.active?.safeUntil ?? 0) &&
            shots.contains { $0.nearMiss && ($0.awarded == nil || $0.awarded == .dodge) }
        let level = approaching ? score.nextMultiplier(at: elapsed) : combo?.multiplier
        if let level, gameplayActive, phase == .flying, elapsed - lastPassFeedback >= 0.14 {
            lastPassFeedback = elapsed
            passImpact.impactOccurred(intensity: 1.2 * (0.25 + 0.1 * CGFloat(level)))
            if approaching || elapsed + 0.14 < nearMissUntil { passImpact.prepare() }
        }
        var activity = combo.map { GameplayNotice.nearMiss($0.multiplier, points: $0.points) }
        if let hit = powers.explosion, elapsed < hit.lastMiss + 1.2, hit.lastMiss >= (combo?.lastMiss ?? -1) {
            let suffix = hit.multiplier > 1 ? "  \(hit.multiplier)×" : ""
            activity = GameplayNotice(.activity, "Exploded!" + suffix, "burst.fill", "+\(hit.points ?? 0)")
        }
        showAnnouncement(activity, on: nearMissLabel, y: primary == nil ? 0 : 52,
                         refresh: combo?.lastMiss != lastMissShown)
        lastMissShown = combo?.lastMiss
    }

    private func awardSurvival(to elapsed: TimeInterval) {
        let before = score.points
        let prior = score.seconds
        score.survive(to: elapsed, stage: pacing.stage)
        if powers.multiplier(elapsed) == 2 { score.points += score.points - before }
        if prior < 30 && score.seconds >= 30 { onAchievement?(.firstFlight) }
        if prior < 600 && score.seconds >= 600 { onAchievement?(.highFlyer) }
        if phase == .flying && (progress.longestLife ?? 0) < 90 {
            progress.recordLife(until: elapsed)
            if (progress.longestLife ?? 0) >= 90 { onAchievement?(.steadyHand) }
        }
        let earned = Int(score.points - before)
        // At a five-minute unlock or life reward the HUD already counts the
        // survival points. Keep the brief notification window for the milestone.
        let milestone = elapsed >= nextLifeAt && (lives.count < 3 || Special(rawValue: Int(elapsed / 300)) != nil)
        if earned > 0 && !milestone {
            pendingRewards.append((GameplayNotice(.reward, "30s survived", "timer", "+\(earned)"), .survival))
        }
    }

    private func fitAnnouncement(_ node: SKSpriteNode) {
        guard node.size.width > 0 else { return }
        node.setScale(min(1, max(1, size.width - 36) / node.size.width))
    }

    private func positionHUD() {
        let safe = view?.safeAreaInsets ?? .zero
        lifeRow.position = CGPoint(x: safe.left + 24, y: size.height - safe.top - 33)
        announcements.position = CGPoint(x: size.width / 2, y: safe.bottom + 46)
    }

    override func didMove(to view: SKView) {
        guard balloon.parent == nil else { return }
        playfield = size
        prepareSounds()
        _ = music
        setupSky()
        setupAnnouncements()
        balloon.alpha = 0.8
        addChild(balloon)
        lifeRow.zPosition = -2
        addChild(lifeRow)
        message.zPosition = -1
        addChild(message)
        prepare()
        restoreIfReady()
    }

    private func prepare() {
        removePickup()
        droneRespawn = nil
        powers = Powers()
        freezeSkip = false
        players.values.forEach { $0.stop() }
        results = nil
        progress = RunProgress()
        progress.lifeStart = 0
        lastPassFeedback = -Double.infinity
        pendingRewards.removeAll()
        rewardTime = 0
        lastRewardTime = nil
        lastMissShown = nil
        breatherUntil = 0
        rotation = Rotation()
        nextLifeAt = 300
        onReset?()
        lifeRow.removeAllChildren()
        lives.removeAll()
        phase = .ready
        style = .selected
        clearShots()
        cooldown.removeAll()
        nextLaunchTime = 0
        pacing = Pacing()
        score = RoundScore(collectionBase: UserDefaults.standard.double(forKey: BalloonStyle.pointsKey))
        updateAnnouncements(at: 0)
        updateScoreDisplay()
        showStartPrompt()
        showBalloon()
    }

    override func didChangeSize(_ oldSize: CGSize) {
        guard balloon.parent != nil else { return }
        // Defer simulation resizing until a live frame with matching view bounds.
        positionHUD()
        for node in [message, announcement, nearMissLabel] { fitAnnouncement(node) }
        if phase == .ready { prepare() }
    }

    private func showBalloon(at point: CGPoint? = nil) {
        flight = Flight(point: point ?? CGPoint(x: size.width / 2, y: size.height * 0.61))
        balloon.position = flight.point
        balloon.removeAllActions()
        balloon.setScale(1)
        balloon.alpha = 0.8
        balloon.removeAllChildren()
        balloon.isHidden = false
        for (index, kind) in Kind.allCases.enumerated() {
            let delay = phase == .ready ? 3.0 : 2.2 + Double(index) * 0.9
            cooldown[kind] = (phase == .ready ? 0 : elapsedTime()) + delay
        }
        let string = UIBezierPath()
        string.move(to: CGPoint(x: 0, y: -39))
        string.addCurve(to: CGPoint(x: 1, y: -78), controlPoint1: CGPoint(x: -11, y: -54), controlPoint2: CGPoint(x: 12, y: -61))
        let thread = SKShapeNode(path: string.cgPath)
        thread.name = "thread"
        thread.strokeColor = threadColor
        thread.lineWidth = 1.6
        balloon.addChild(thread)
        thread.run(.repeatForever(.sequence([.rotate(byAngle: 0.08, duration: 1), .rotate(byAngle: -0.08, duration: 1)])))
        let sprite = SKSpriteNode(texture: (powers.active == .black ? blackTexture : texture(for: style)))
        sprite.name = "body"
        sprite.position.y = -4
        balloon.addChild(sprite)
        refreshBalloon()
        if phase == .ready {
            for _ in 0..<3 { addLife() }
        }
    }

    private func texture(for style: BalloonStyle) -> SKTexture {
        if let cached = balloonTextures[style] { return cached }
        let texture = SKTexture(image: style.image(darkAppearance))
        balloonTextures[style] = texture
        return texture
    }

    private func updateHalo() {
        balloon.childNode(withName: "halo")?.removeFromParent()
        guard powers.active != .black, let image = style.halo else { return }
        let halo = SKSpriteNode(texture: SKTexture(image: image))
        halo.name = "halo"
        halo.zPosition = -0.25 // Behind the body and incoming shots.
        balloon.addChild(halo)
    }

    func refreshBalloon() {
        style = .selected
        balloon.alpha = powers.active == .black ? 1 : 0.8
        updateHalo()
        balloon.childNode(withName: "shield")?.removeFromParent()
        if powers.shield {
            let bubble = SKShapeNode(circleOfRadius: 47)
            bubble.name = "shield"
            bubble.lineWidth = 3
            bubble.strokeColor = .white
            bubble.fillColor = Power.shield.tint.withAlphaComponent(0.15)
            bubble.zPosition = -0.1
            balloon.addChild(bubble)
        }
        (balloon.childNode(withName: "body") as? SKSpriteNode)?.texture = (powers.active == .black ? blackTexture : texture(for: style))
        (balloon.childNode(withName: "thread") as? SKShapeNode)?.strokeColor = threadColor
    }

    private func addLife() {
        guard lives.count < 3 else { return }
        let icon = SKSpriteNode(texture: lifeTexture)
        icon.setScale(0.32)
        icon.position.x = CGFloat(lives.count) * 26
        lifeRow.addChild(icon)
        lives.append(icon)
    }

    private func checkRewards() {
        let elapsed = elapsedTime()
        guard !lives.isEmpty else { return }
        guard elapsed >= nextLifeAt else { return }
        let unlock = Special(rawValue: Int(elapsed / 300))
        if unlock != nil || lives.count < 3 { milestone.notificationOccurred(.success) }
        defer {
            if let unlock {
                pendingRewards.append((GameplayNotice(.unlock, unlock.title, unlock == .homing ? unlock.symbol : "lock.open.fill", "Unlocked"), .unlock))
            }
        }
        // Consume milestones even at full health so lives cannot be banked.
        nextLifeAt = (floor(elapsed / 300) + 1) * 300
        guard lives.count < 3 else { return }
        pendingRewards.append((GameplayNotice(.reward, "Extra life", "heart.fill", "+1"), .life))
        addLife()
        lives.last?.run(.sequence([.scale(to: 0.44, duration: 0.16), .scale(to: 0.32, duration: 0.18)]))
    }

    func balloonHit(at point: CGPoint) -> CGPoint? {
        guard gameplayActive, phase == .ready || phase == .flying, !balloon.isHidden,
              balloon.parent != nil else { return nil }
        let offset = CGPoint(x: point.x - balloon.position.x, y: point.y - balloon.position.y)
        return hypot(offset.x / (Flight.rx + 7), offset.y / (Flight.ry + 7)) <= 1 ? offset : nil
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let touch = touches.first, let offset = balloonHit(at: touch.location(in: self)) else { return }
        tapImpact.impactOccurred(intensity: 0.32)
        deformBalloon(contact: offset)
        launchBalloon(offset: offset)
    }

    // Work in scene points so a diagonal tap follows the finger on the oval.
    private func deformBalloon(contact: CGPoint, impactSpeed: CGFloat? = nil) {
        guard !UIAccessibility.isReduceMotionEnabled,
              let body = balloon.childNode(withName: "body") as? SKSpriteNode,
              let thread = balloon.childNode(withName: "thread") else { return }
        let length = hypot(contact.x, contact.y)
        let nx = impactSpeed == nil && length < 2 ? 0 : contact.x / length
        let ny = impactSpeed == nil && length < 2 ? -1 : contact.y / length
        let radius = 1 / hypot(nx / Flight.rx, ny / Flight.ry)
        let depth = impactSpeed.map { 5 + 7 * min(1, $0 / Flight.tapSpeed) } ?? 11
        func displacement(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            let along = x * nx + y * ny
            let across = y * nx - x * ny
            let axial: CGFloat
            if impactSpeed != nil {
                // Flatten the cap, keeping a little curvature at the contact face.
                axial = -0.88 * max(0, along - radius + depth)
            } else {
                let distance = (along - radius) * (along - radius) + across * across
                axial = -depth * exp(-distance / 350)
            }
            let bulge = depth * 0.14 * min(1, max(0, -along / radius))
            let lateral = depth * 0.19 * across / 32
            return CGPoint(x: (axial - bulge) * nx - lateral * ny,
                           y: (axial - bulge) * ny + lateral * nx)
        }

        let columns = 16, rows = 20
        let grid = SKWarpGeometryGrid(columns: columns, rows: rows)
        let width = body.size.width, height = body.size.height
        var rest = [SIMD2<Float>](), delta = [SIMD2<Float>]()
        for row in 0...rows {
            for column in 0...columns {
                let u = CGFloat(column) / CGFloat(columns)
                let v = CGFloat(row) / CGFloat(rows)
                let offset = displacement((u - 0.5) * width, (v - 0.5) * height + body.position.y)
                rest.append(SIMD2(Float(u), Float(v)))
                delta.append(SIMD2(Float(offset.x / width), Float(offset.y / height)))
            }
        }
        let knot = displacement(0, -39)
        func frame(_ amount: CGFloat) -> SKWarpGeometryGrid {
            grid.replacingByDestinationPositions(positions: rest.indices.map { rest[$0] + delta[$0] * Float(amount) })
        }
        let initial: CGFloat = impactSpeed == nil ? 0 : 0.7
        body.warpGeometry = frame(initial)
        thread.position = CGPoint(x: knot.x * initial, y: knot.y * initial)
        var warps = [SKAction](), moves = [SKAction]()
        for (amount, duration): (CGFloat, TimeInterval) in [(1, impactSpeed == nil ? 0.075 : 0.04),
                                                            (1, 0.04), (-0.19, 0.13), (0, 0.15)] {
            guard let warp = SKAction.warp(to: frame(amount), duration: duration) else {
                body.warpGeometry = nil
                thread.position = .zero
                return
            }
            let follow = SKAction.move(to: CGPoint(x: knot.x * amount, y: knot.y * amount), duration: duration)
            warp.timingMode = .easeInEaseOut
            follow.timingMode = .easeInEaseOut
            warps.append(warp)
            moves.append(follow)
        }
        warps.append(.run { [weak body] in body?.warpGeometry = nil })
        body.run(.sequence(warps), withKey: "deformation")
        thread.run(.sequence(moves), withKey: "deformation")
    }

    func playAgain() {
        guard phase == .over, gameplayActive else { return }
        nextStormAt = 0
        prepare()
        launchBalloon(offset: .zero)
    }

    private func launchBalloon(offset: CGPoint) {
        if phase == .ready {
            phase = .flying
            message.isHidden = true
            onGameStart?()
        }
        flight.tap(offset: offset)
        saveRound()
    }

    override func update(_ currentTime: TimeInterval) {
        positionHUD()
        defer { lastTime = currentTime }
        guard gameplayActive else { return }
        applyPlayfieldSize()
        guard size == playfield else { return }
        if let lastTime {
            let skyDelta = min(1.0 / 20, max(0, currentTime - lastTime))
            advanceClouds(by: skyDelta)
            advanceWeather(skyDelta)
        }
        if phase == .ready && musicEnabled { music.update(0, stage: .normal, special: false) }
        guard phase == .flying || phase == .popping else { return }
        if !lives.isEmpty {
            advanceRound(to: elapsedTime())
            let previousAge = powers.pickup == nil ? 0 : powers.fallAge ?? 0
            let delta = max(0, currentTime - (lastTime ?? currentTime))
            updatePowers(at: elapsedTime(), delta: delta)
            if previousAge < 0.5, (powers.fallAge ?? 0) >= 0.5, let item = powers.pickup, let onPowerIntro,
               !UserDefaults.standard.bool(forKey: item.introKey) {
                onPowerIntro(item, powers.pickupDuration.map { Int($0) })
                return
            }
        }
        defer {
            updateAnnouncements(at: elapsedTime())
            trackSounds()
        }
        checkRewards()
        if !testing && elapsedTime() - lastSave >= 1 { saveRound() }
        guard phase == .flying, let lastTime else { return }
        if musicEnabled {
            music.update(elapsedTime(), stage: pacing.stage, special: rotation.active != nil)
        }
        remainder += min(0.1, max(0, currentTime - lastTime))
        while remainder >= Flight.dt && phase == .flying {
            remainder -= Flight.dt
            let previousBalloon = flight.point
            let incoming = flight.velocity
            let alive = flight.step(size, feather: powers.active == .feather)
            if incoming.dx * flight.velocity.dx < 0 {
                deformBalloon(contact: CGPoint(x: incoming.dx < 0 ? -1 : 1, y: 0), impactSpeed: abs(incoming.dx))
            } else if incoming.dy > 0 && flight.velocity.dy < 0 && flight.point.y == size.height - Flight.ry {
                deformBalloon(contact: CGPoint(x: 0, y: 1), impactSpeed: incoming.dy)
            }
            balloon.position = flight.point
            if !alive {
                guard powers.active == .black || powers.shield else {
                    pop()
                    return
                }
                if powers.active != .black {
                    powers.shield = false
                    refreshBalloon()
                }
                flight.bounceFromBottom()
                balloon.position = flight.point
                deformBalloon(contact: CGPoint(x: 0, y: -1), impactSpeed: abs(incoming.dy))
            }
            if !lightningContact() {
                shieldedContact = false
            } else if powers.active != .black && !shieldedContact {
                if powers.shield {
                    powers.shield = false
                    shieldedContact = true
                    refreshBalloon()
                } else { pop(); return }
            }
            collectPower(at: elapsedTime())
            if powers.active == .freeze {
                freezeSkip.toggle()
                if freezeSkip { continue }
            }
            advanceShots(previousBalloon: previousBalloon)
        }
        updateScoreDisplay()
    }

    private func awardPass(_ shot: inout Shot) {
        if powers.active == .black {
            if shot.awarded == nil { shot.awarded = .suppressed }
            return
        }
        let before = score.points
        if shot.awarded == nil {
            if !shot.nearMiss { score.combo = nil }
            plainDodge = !shot.nearMiss
            dodgePulse += 1
            shot.awarded = .dodge
            if let type = rotation.active?.type {
                score.points += type.points
                if type == .loop { progress.planes = (progress.planes ?? 0) + 1 }
                if type == .homing { progress.rockets = (progress.rockets ?? 0) + 1 }
                if type == .eagle { progress.birds += 1 }
            } else {
                score.dodge(shot.kind, stage: pacing.stage)
                for milestone in progress.dodge(shot.kind) { onAchievement?(milestone) }
            }
        }
        let factor = powers.multiplier(elapsedTime())
        if factor == 2 { score.points += score.points - before }
        if shot.nearMiss && shot.awarded == .dodge {
            let beforeBonus = score.points
            shot.awarded = .nearMiss
            sound(.nearMiss)
            score.nearMiss(at: elapsedTime(), stage: pacing.stage, special: rotation.active?.type)
            if factor == 2 { score.points += score.points - beforeBonus }
            let earned = Int(score.points - before)
            score.combo?.points = earned
            progress.bestCombo = max(progress.bestCombo ?? 0, score.combo?.multiplier ?? 1)
            if score.combo?.multiplier == 3 { onAchievement?(.hatTrick) }
            progress.closeCalls += 1
            if progress.closeCalls == 3 { onAchievement?(.closeCalls) }
        }
    }

    private func advanceShots(previousBalloon: CGPoint) {
        let elapsed = elapsedTime()
        advanceWaves()
        for index in shots.indices.reversed() {
            var shot = shots[index]
            let kind = shot.kind
            let previousPoint = shot.node.position
            if let event = rotation.active, event.type == .drone, elapsed < event.safeUntil - 1.5 {
                continue
            }
            if let type = rotation.active?.type { steer(&shot, type: type) }
            let point = shot.position(at: shot.age + Flight.dt)
            shot.age += Flight.dt
            let u = min(1, shot.age / shot.duration)
            shot.node.position = point
            let outside = point.x < -40 || point.x > size.width + 40 || point.y < -40 || point.y > size.height + 40
            let finished = rotation.active?.type != .drone && (u >= 1 || outside)
            if rotation.active?.type == .drone {
                // The front-facing camera stays level through a reversal.
                shot.node.xScale = 1
                shot.node.zRotation = 0
            } else if rotation.active?.type == .eagle {
                let motion = CGVector(dx: point.x - previousPoint.x, dy: point.y - previousPoint.y)
                poseEagle(shot.node, age: shot.age, velocity: motion, bank: shot.guidance?.bank, diving: shot.guidance?.eagleDiving == true)
            } else if rotation.active?.type == .bat {
                // The bat faces the player. Lean with the actual flight path
                // without flipping its silhouette at the midpoint of a U-turn.
                let dx = point.x - previousPoint.x
                let dy = point.y - previousPoint.y
                shot.node.zRotation = 0.75 * dx * dy / max(0.0001, dx * dx + dy * dy)
            } else if let v = shot.guidance?.velocity {
                shot.node.xScale = v.dx >= 0 ? 1 : -1
                shot.node.zRotation = atan2(v.dy, abs(v.dx)) * shot.node.xScale
            } else {
                let facing: CGFloat = shot.span >= 0 ? 1 : -1
                shot.node.zRotation = atan2((point.y - previousPoint.y) * facing,
                                            (point.x - previousPoint.x) * facing)
            }
            if let event = rotation.active, elapsed < event.safeUntil {
                shot.node.alpha = 0.45
                shots[index] = shot
                continue
            }
            shot.node.alpha = 1
            let dx = point.x - flight.point.x, dy = point.y - flight.point.y
            let radius = 12 * kind.sizeScale(for: rotation.active?.type)
            let hitX = Flight.rx + radius, hitY = Flight.ry + radius
            if hypot(dx / hitX, dy / hitY) <= 1 {
                if absorb(index) { continue }
                pop()
                return
            }
            if !shot.nearMiss && hypot(dx / (hitX + 50), dy / (hitY + 50)) <= 1 {
                if !shot.dodged { passImpact.prepare(); popImpact.prepare() }
                shot.dodged = true
                shot.nearMiss = hypot(dx / (hitX + 15), dy / (hitY + 15)) <= 1
            }
            // A close approach during Explosive Touch stays ineligible even if
            // the boost expires before the projectile starts moving away.
            if powers.active == .black && shot.dodged {
                if shot.awarded == nil { shot.awarded = .suppressed }
                if shot.awarded == .dodge { shot.nearMiss = false }
            }
            // Compare relative positions so a tap that moves the balloon away also counts.
            // A second approach can upgrade a dodge, but never repeat the base award.
            if shot.dodged && (shot.awarded == nil || (shot.nearMiss && shot.awarded == .dodge)) {
                let previousDistance = hypot(previousPoint.x - previousBalloon.x,
                                             previousPoint.y - previousBalloon.y)
                if hypot(dx, dy) > previousDistance || finished {
                    awardPass(&shot)
                }
            }
            shots[index] = shot
            if finished {
                shot.node.removeFromParent()
                shots.remove(at: index)
                if elapsed < 30 {
                    cooldown[kind] = min(30, elapsed + Double.random(in: 1.1...2.1))
                }
            }
        }
        if let event = rotation.active {
            launchSpecial(event, at: elapsed)
            return
        }
        guard !rotation.draining else { return }
        guard elapsed >= nextLaunchTime, shots.count < shotLimit(at: elapsed) else { return }
        let eligible = Kind.allCases.filter { elapsed >= $0.unlock && elapsed >= cooldown[$0, default: 0] }
        for kind in eligible.shuffled() {
            cooldown[kind] = elapsed + 0.25
            if launch(kind, at: elapsed) { break }
        }
    }

    private func clearShots() {
        for node in waveNodes { node.removeFromParent() }
        waveNodes.removeAll()
        rotation.active?.waves.removeAll()
        for shot in shots { shot.node.removeFromParent() }
        shots.removeAll()
    }

    // Project both paths on the same fixed simulation clock. Check the closest
    // relative point within each step as well as the endpoints.
    private func hasClearPath(_ candidate: Shot) -> Bool {
        for other in shots where candidate.node !== other.node {
            let type = rotation.active?.type
            let clearance = candidate.kind.clearanceRadius * candidate.kind.sizeScale(for: type)
                + other.kind.clearanceRadius * other.kind.sizeScale(for: type) + 3
            let end = min(candidate.duration - candidate.age, other.duration - other.age)
            var dx = candidate.node.position.x - other.node.position.x
            var dy = candidate.node.position.y - other.node.position.y
            if dx * dx + dy * dy <= clearance * clearance { return false }
            var t: CGFloat = 0
            while t < end {
                t = min(end, t + Flight.dt)
                let a = candidate.position(at: candidate.age + t)
                let b = other.position(at: other.age + t)
                let vx = a.x - b.x - dx, vy = a.y - b.y - dy
                let speed2 = vx * vx + vy * vy
                let f = speed2 > 0 ? max(0, min(1, -(dx * vx + dy * vy) / speed2)) : 0
                let x = dx + f * vx, y = dy + f * vy
                if x * x + y * y <= clearance * clearance { return false }
                dx = a.x - b.x
                dy = a.y - b.y
            }
        }
        return true
    }

    private func launch(_ kind: Kind, at elapsed: TimeInterval) -> Bool {
        guard shots.count < shotLimit(at: elapsed) else { return false }
        let distance = size.width + 80
        let baseDuration = kind.crossingDuration(width: size.width) / pacing.launchSpeed(at: elapsed)
        let occupied = shots.map { LaunchRegion(entry: $0.entry, height: size.height) }
        let regions = LaunchRegion.all.filter { $0.allows(kind) && !occupied.contains($0) }.shuffled()
        let edgeTime = kind.timeFraction(for: 40 / distance)
        let color = Int.random(in: palette.indices)
        let node = makeShot(kind, colorIndex: color)
        let explosive = powers.active == .black && elapsed < powers.until
        let clearance = Flight.ry + kind.clearanceRadius + (explosive ? CGFloat.random(in: 8...55) : 0)
        let preferAbove = explosive && Bool.random()
        var prediction = flight
        var predicted = [flight.point]
        var landed = false

        for region in regions {
            let startX: CGFloat = region.left ? -40 : size.width + 40
            let span = region.left ? distance : -distance
            // Sample slopes within the selected third. Lower entries climb,
            // upper entries descend and the middle stays close to level.
            let slopes: [CGFloat]
            switch region.band {
            case 0: slopes = (1...12).map { CGFloat($0) * 0.14 + .random(in: 0...0.12) }
            case 2: slopes = (1...12).map { -CGFloat($0) * 0.14 - .random(in: 0...0.12) }
            default: slopes = [-0.20, -0.10, 0, 0.10, 0.20]
            }
            var candidates = slopes.shuffled()
            if explosive && region.band == 1 {
                // Keep side entry, but allow a steeper intercept near the ceiling or floor.
                let steep = (1...20).map { CGFloat($0) * 0.15 + 0.2 }
                candidates += steep.flatMap { [$0, -$0] }.shuffled()
            }
            for slope in candidates {
                let rise = slope * distance
                // Rotate the nominal crossing without speeding up steep shots.
                // Preserve the plane's glide relative to its new line of travel.
                let travel = rise - kind.rise(1)
                let duration = baseDuration * hypot(distance, rise) / hypot(distance, kind.rise(1))
                func yOffset(_ u: CGFloat) -> CGFloat { travel * kind.progress(u) + kind.rise(u) }
                let target: CGPoint
                let aimTime: CGFloat
                if kind == .plane && !explosive {
                    target = flight.point
                    aimTime = kind.timeFraction(for: (target.x - startX) / span)
                } else {
                    // Reuse the natural balloon trajectory across candidate angles.
                    var crossing: (CGFloat, CGPoint)?
                    var above = -CGFloat.infinity
                    var below = CGFloat.infinity
                    for tick in 1...Int(ceil(duration / Flight.dt)) {
                        if tick >= predicted.count {
                            if landed { break }
                            let boosted = elapsed + Double(tick) * Flight.dt < powers.until
                            if !prediction.step(size, feather: powers.active == .feather && boosted) {
                                guard explosive && boosted else { landed = true; break }
                                prediction.bounceFromBottom()
                            }
                            predicted.append(prediction.point)
                        }
                        let u = min(1, CGFloat(tick) * Flight.dt / duration)
                        let x = startX + span * kind.progress(u)
                        let point = predicted[tick]
                        if explosive {
                            // Find safe launch heights over the entire pass, including bounces.
                            let dx = x - point.x
                            if abs(dx) < clearance {
                                let dy = sqrt(clearance * clearance - dx * dx)
                                let origin = point.y - yOffset(u)
                                above = max(above, origin + dy)
                                below = min(below, origin - dy)
                            }
                        }
                        if crossing == nil && (region.left ? x >= point.x : x <= point.x) {
                            crossing = (u, point)
                            if !explosive { break }
                        }
                    }
                    guard let crossing else { continue }
                    aimTime = crossing.0
                    if explosive {
                        let offsets = preferAbove ? [above, below] : [below, above]
                        guard let origin = offsets.first(where: { height in
                            let y = height + yOffset(edgeTime)
                            let aimY = height + yOffset(aimTime)
                            return y >= 12 && y <= size.height - 12 &&
                                aimY >= 0 && aimY <= size.height &&
                                LaunchRegion(entry: CGPoint(x: region.left ? 0 : size.width, y: y), height: size.height) == region
                        }) else { continue }
                        target = CGPoint(x: crossing.1.x, y: origin + yOffset(aimTime))
                    } else {
                        target = crossing.1
                    }
                }
                let startY = target.y - yOffset(aimTime)
                let entry = CGPoint(x: region.left ? 0 : size.width, y: startY + yOffset(edgeTime))
                guard entry.y >= 12, entry.y <= size.height - 12,
                      LaunchRegion(entry: entry, height: size.height) == region,
                      canLaunch(from: entry, in: size, at: elapsed) else { continue }
                if kind != .plane && !explosive {
                    guard abs(target.y - flight.point.y) > Flight.ry,
                          (0...100).allSatisfy({ sample in
                              let t = CGFloat(sample) / 100
                              let dx = startX + span * kind.progress(t) - flight.point.x
                              let dy = startY + yOffset(t) - flight.point.y
                              return hypot(dx / (Flight.rx + 14), dy / (Flight.ry + 14)) >= 1
                          }) else { continue }
                }
                if pacing.stage == .normal || pacing.stage == .frenzy {
                    let limit = min(1, (pacing.endsAt - elapsed) / duration)
                    guard limit > aimTime else { continue }
                    let y = startY + yOffset(limit)
                    if limit < 1 && y >= -40 && y <= size.height + 40 { continue }
                }
                node.position = CGPoint(x: startX, y: startY)
                let candidate = Shot(kind: kind, node: node, color: color, target: target, entry: entry,
                                     origin: node.position, span: span, duration: duration,
                                     flipStart: nil, verticalTravel: travel)
                guard hasClearPath(candidate) else { continue }
                node.xScale = region.left ? 1 : -1
                node.zPosition = 2
                addChild(node)
                shots.append(candidate)
                nextLaunchTime = elapsed + pacing.launchGap(at: elapsed)
                return true
            }
        }
        return false
    }

    func patch(_ parent: SKNode, _ color: UIColor, _ points: [(CGFloat, CGFloat)]) {
        let path = UIBezierPath()
        path.move(to: CGPoint(x: points[0].0, y: points[0].1))
        for (x, y) in points.dropFirst() { path.addLine(to: CGPoint(x: x, y: y)) }
        path.close()
        let shape = SKShapeNode(path: path.cgPath)
        shape.fillColor = color
        shape.strokeColor = .clear
        parent.addChild(shape)
    }

    private func drawDrone(in body: SKNode) {
        let slate = FloatoonArt.ui(0x515E78)
        let shell = FloatoonArt.ui(0x8493A8)
        for sign: CGFloat in [-1, 1] {
            let side = SKNode()
            side.xScale = sign
            body.addChild(side)
            patch(side, slate, [(3, 2), (10, 13), (13, 13), (8, 0)])
            patch(side, shell, [(5, 3), (20, 3), (17, -8), (15, -8), (15, -1), (6, -3)])
            for rear in [true, false] {
                let blade = SKShapeNode(rectOf: CGSize(width: rear ? 14 : 18, height: 3), cornerRadius: 1.5)
                blade.position = rear ? CGPoint(x: 11, y: 13) : CGPoint(x: 18, y: 4)
                blade.fillColor = slate
                blade.strokeColor = .clear
                side.addChild(blade)
                blade.run(.repeatForever(.sequence([.scaleX(to: 0.56, duration: 0.07),
                                                   .scaleX(to: 1, duration: 0.07)])))
            }
        }
        patch(body, slate, [(-11, 3), (11, 3), (7, -10), (-7, -10)])
        patch(body, shell, [(-11, 3), (-7, 8), (7, 8), (11, 3), (7, -2), (-7, -2)])
        let lens = SKShapeNode(circleOfRadius: 3.5)
        lens.position.y = -4
        lens.fillColor = FloatoonArt.ui(0xF0BF76)
        lens.strokeColor = .clear
        body.addChild(lens)
    }

    private func drawEagle(in body: SKNode) {
        let chestnut = FloatoonArt.ui(0x926143)
        let cream = FloatoonArt.ui(0xFFF0CD)
        func wing(_ near: Bool) {
            let wing = SKNode()
            wing.name = near ? "nearWing" : "farWing"
            body.addChild(wing)
            patch(wing, near ? chestnut : FloatoonArt.ui(0x704839),
                  [(7, 0), (0, 16), (-15, 23), (-11, 15), (-20, 17), (-12, 5), (-4, 0)])
        }
        wing(false)
        patch(body, cream, [(-10, 2), (-24, 5), (-24, -6), (-10, -4)])
        patch(body, chestnut, [(-18, -3), (-8, 4), (9, 6), (14, 0), (6, -7), (-7, -7)])
        wing(true)
        patch(body, cream, [(2, 3), (9, 10), (17, 9), (20, 4), (13, -2), (6, -4), (8, 2)])
        patch(body, FloatoonArt.ui(0xCD8D42), [(17, 7), (25, 3), (23, -2), (21, 1), (16, 2)])
    }

    private func poseEagle(_ node: SKNode, age: CGFloat, velocity: CGVector, bank: BankedTurn? = nil, diving: Bool = false) {
        // Face the actual direction of travel, including after a reversal.
        let sign: CGFloat = velocity.dx < 0 ? -1 : 1
        node.xScale = sign
        node.zRotation = atan2(velocity.dy * sign, abs(velocity.dx))
        let phase = (age + 2.15).truncatingRemainder(dividingBy: 2.4)
        let stroke = phase > 0 && phase < 0.8 ? (1 - cos(phase * 2 * .pi / 0.8)) / 2 : 0
        let progress = bank.map { max(0, min(1, (age - $0.start) / ($0.end - $0.start))) } ?? 0
        let tuck = 0.60 * sin(.pi * progress)
        let sweep = diving ? 0.78 : max(0.45 * stroke, tuck)
        let body = node.children.first
        let near = body?.childNode(withName: "nearWing")
        let far = body?.childNode(withName: "farWing")
        near?.yScale = -(0.90 - sweep)
        far?.yScale = 1 - sweep
        near?.zRotation = -0.13 - 0.55 * sweep
        far?.zRotation = 0.15 + 0.55 * sweep
    }

    private func makeShot(_ kind: Kind, colorIndex: Int, special: Special? = nil) -> SKNode {
        let node = SKNode()
        let root = SKNode()
        root.name = kind.rawValue
        // Keep heading and horizontal mirroring independent of the artwork scale.
        node.setScale(kind.sizeScale(for: special))
        root.addChild(node)
        if special == .eagle {
            drawEagle(in: node)
            return root
        }
        @discardableResult
        func oval(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ fill: UIColor) -> SKShapeNode {
            let shape = SKShapeNode(ellipseOf: CGSize(width: w, height: h))
            shape.position = CGPoint(x: x, y: y)
            shape.fillColor = fill
            shape.strokeColor = .clear
            node.addChild(shape)
            return shape
        }
        if special == .drone {
            drawDrone(in: node)
        } else if special == .bat {
            let charcoal = FloatoonArt.ui(0x414757)
            for side: CGFloat in [-1, 1] {
                let wing = SKNode()
                wing.xScale = side
                node.addChild(wing)
                patch(wing, FloatoonArt.ui(0x727884),
                      [(3, 3), (13, 13), (24, 10), (19, 4), (18, -4),
                       (13, -2), (9, -9), (4, -5)])
                wing.run(.repeatForever(.sequence([.scaleY(to: -0.55, duration: 0.16),
                                                   .scaleY(to: 1, duration: 0.16)])))
            }
            patch(node, charcoal, [(-8, 13), (-3, 7), (3, 7), (8, 13), (7, -3),
                                   (0, -11), (-7, -3)])
            for x: CGFloat in [-3, 3] {
                oval(x, 2, 2.8, 2.8, FloatoonArt.ui(0xF4D283))
            }
        } else if kind == .plane {
            let main = FloatoonArt.ui(special == .loop ? 0xB674AE : 0xCD8D42)
            let fold = FloatoonArt.ui(special == .loop ? 0xE3B7D9 : 0xF0BF76)
            let shade = FloatoonArt.ui(special == .loop ? 0x794469 : 0x85501E)
            patch(node, main, [(27, 3), (-25, 13), (-11, -1), (-15, -13)])
            patch(node, shade, [(27, 3), (-11, -1), (-15, -13), (-3, -5)])
            patch(node, fold, [(27, 3), (-11, -1), (-5, -9)])
        } else if kind == .bird {
            let colors: [UInt32] = [0x52658D, 0x6D5897, 0x926143, 0x995F78, 0x9D5148, 0x547553]
            let slate = FloatoonArt.ui(colors[colorIndex])
            patch(node, slate, [(-19, -9), (-12, 1), (0, 1), (10, 8), (16, 7),
                               (23, 2), (15, 1), (11, -5), (3, -8)])
            let wing = SKNode()
            patch(wing, slate, [(8, 0), (-7, 15), (-24, 21), (-15, 6), (-4, -3)])
            node.addChild(wing)
            wing.run(.repeatForever(.sequence([.scaleY(to: -0.65, duration: 0.19),
                                               .scaleY(to: 1, duration: 0.19)])))
        } else {
            let shell = FloatoonArt.ui(special == .homing ? 0xB45D91 : 0xDB6137)
            let trail = FloatoonArt.ui(0xD69549)
            let body = SKShapeNode(rectOf: CGSize(width: 26, height: 15), cornerRadius: 4)
            body.fillColor = shell
            body.strokeColor = .clear
            node.addChild(body)
            patch(node, shell, [(15, -7), (26, 0), (15, 7)])
            for (x, y, length) in [(-24.0, 4.0, 10.0), (-27.0, -3.0, 15.0)] {
                let dash = SKShapeNode(rectOf: CGSize(width: length, height: 2.6), cornerRadius: 1.3)
                dash.position = CGPoint(x: x, y: y)
                dash.strokeColor = .clear
                dash.fillColor = trail
                node.addChild(dash)
                dash.run(.repeatForever(.sequence([.scaleX(to: 0.54, duration: 0.10),
                                                   .scaleX(to: 1, duration: 0.10)])))
            }
            if special == .homing {
                oval(7, 0, 6, 6, FloatoonArt.ui(0xF4D283))
            }
        }
        return root
    }

    private var droneRespawn: CGPoint?

    private func resetDrone() {
        let start = CGPoint(x: size.width / 2, y: 44)
        let center = CGPoint(x: size.width / 2, y: size.height * 0.61)
        droneRespawn = center
        for index in shots.indices {
            let old = shots[index]
            old.node.position = start
            old.node.zRotation = 0
            old.node.alpha = 0.45
            shots[index] = Shot(kind: old.kind, node: old.node, color: old.color,
                                target: center, entry: start, origin: start, span: old.span,
                                duration: old.duration, guidance: Guidance(velocity: .zero))
        }
    }

    private func pop() {
        guard phase == .flying, let icon = lives.popLast() else { return }
        removePickup()
        powers.shield = false
        powers.active = nil
        powers.noticeUntil = 0
        // The initial impact is at or near the UIKit ceiling. Reinforce it
        // with a brief tail during the pop animation.
        let strength: CGFloat = lives.isEmpty ? 1 : 0.90
        popImpact.impactOccurred(intensity: strength)
        popImpact.prepare()
        run(.sequence([.wait(forDuration: 0.045), .run { [weak self] in
            guard let self, gameplayActive, phase == .popping else { return }
            popImpact.impactOccurred(intensity: strength * 0.20)
        }]), withKey: "popHapticTail")
        for child in balloon.children { child.removeAction(forKey: "deformation") }
        (balloon.childNode(withName: "body") as? SKSpriteNode)?.warpGeometry = nil
        balloon.childNode(withName: "thread")?.position = .zero
        balloon.setScale(1)
        sound(.pop)
        cancelFrenzy(at: elapsedTime())
        score.combo = nil
        progress.recordLife(until: elapsedTime())
        if (progress.longestLife ?? 0) >= 90 { onAchievement?(.steadyHand) }
        progress.dodgedThisLife.removeAll()
        rotation.active?.clean = false
        if rotation.active?.type == .drone && !lives.isEmpty {
            onDroneRespawn?(true)
            resetDrone()
            rotation.active?.safeUntil = elapsedTime() + 2.0
        } else {
            clearShots()
            if rotation.active != nil { nextLaunchTime = elapsedTime() + 2.2 }
        }
        music.quiet(lives.isEmpty ? 0.65 : 0.16)
        phase = .popping
        if lives.isEmpty {
            if !testing { try? FileManager.default.removeItem(at: Self.saveURL) }
            onGameOver?()
            score.survive(to: elapsedTime(), stage: pacing.stage)
            if !testing { finishRound() }
        }
        updateScoreDisplay()
        let reduced = UIAccessibility.isReduceMotionEnabled
        let squashTime = reduced ? 0 : 0.06
        let burstColor = balloonColor
        let position = flight.point
        icon.run(.sequence([.wait(forDuration: squashTime), .removeFromParent()]))
        burstRing(in: lifeRow, at: icon.position, color: lifeColor, radius: 5, delay: squashTime, reduced: reduced)
        remainder = 0
        let squash = SKAction.group([.scaleX(to: reduced ? 1 : 1.14, duration: squashTime),
                                     .scaleY(to: reduced ? 1 : 0.90, duration: squashTime)])
        balloon.run(.sequence([squash, .hide(), .run { [weak self] in
            guard let self else { return }
            balloon.setScale(1)
            burstRing(in: self, at: position, color: burstColor, radius: 15, reduced: reduced)
            guard !reduced else { return }
            for index in 0..<7 {
                let angle = CGFloat(index) * 2 * .pi / 7 + 0.23
                let length: CGFloat = 48 + CGFloat(index % 3) * 9
                let piece = SKNode()
                patch(piece, burstColor, [(-4, -2), (4, 0), (-1, 3)])
                piece.position = position
                piece.zRotation = angle
                addChild(piece)
                let move = SKAction.moveBy(x: cos(angle) * length, y: sin(angle) * length - 10, duration: 0.42)
                move.timingMode = .easeOut
                piece.run(.sequence([.group([move, .rotate(byAngle: 1.6, duration: 0.42),
                                             .fadeOut(withDuration: 0.42)]), .removeFromParent()]))
            }
        }]))
        let popPoint = droneRespawn ?? (flight.point.y < size.height * 0.30 ? nil : flight.point)
        saveRound()
        run(.sequence([.wait(forDuration: 0.7), .run { [weak self] in
            guard let self else { return }
            guard phase == .popping else { return }
            if lives.isEmpty {
                phase = .over
                sound(.gameOver)
                if testing { onPracticeEnd?(GameplayNotice(.mode, "Game Over", "flag.fill")) }
                if let results { onResults?(results) }
            } else {
                if droneRespawn != nil { onDroneRespawn?(false) }
                progress.lifeStart = elapsedTime()
                droneRespawn = nil
                var spawn = popPoint ?? CGPoint(x: size.width / 2, y: size.height * 0.61)
                if let i = charged {
                    let center = clouds[i].state.position
                    if abs(spawn.x - center.x) < 120 && abs(spawn.y - center.y) < 110 {
                        spawn.x = center.x < size.width / 2 ? size.width * 0.8 : size.width * 0.2
                    }
                }
                showBalloon(at: spawn)
                balloon.alpha = 0
                balloon.run(.fadeAlpha(to: 0.8, duration: 0.22))
                phase = .flying
            }
        }]))
    }

    private func burstRing(in parent: SKNode, at position: CGPoint, color: UIColor,
                           radius: CGFloat, delay: TimeInterval = 0, reduced: Bool) {
        let ring = SKShapeNode(circleOfRadius: radius)
        ring.position = position
        ring.strokeColor = color
        ring.lineWidth = 1.4
        ring.alpha = 0
        parent.addChild(ring)
        let grow = SKAction.scale(to: reduced ? 1 : 3.2, duration: 0.32)
        grow.timingMode = .easeOut
        ring.run(.sequence([.wait(forDuration: delay), .fadeAlpha(to: 0.72, duration: 0),
                            .group([grow, .fadeOut(withDuration: 0.32)]), .removeFromParent()]))
    }

    private struct Cloud {
        var state: SavedCloud
        var respawnIn: TimeInterval?
    }

    // Draw the sky with Core Animation, using the same clock as gameplay.
    // This avoids a second full-screen SpriteKit renderer.
    let cloudLayer = CALayer()
    private var clouds: [Cloud] = []
    private var cloudShapes: [CAShapeLayer] = []

    private static let cloudPath: CGPath = {
        let path = UIBezierPath()
        path.move(to: CGPoint(x: -30, y: -13))
        path.addCurve(to: CGPoint(x: -31, y: 13),
                      controlPoint1: CGPoint(x: -49, y: -13), controlPoint2: CGPoint(x: -49, y: 13))
        path.addCurve(to: CGPoint(x: -16, y: 17),
                      controlPoint1: CGPoint(x: -28, y: 20), controlPoint2: CGPoint(x: -21, y: 21))
        path.addCurve(to: CGPoint(x: 22, y: 10),
                      controlPoint1: CGPoint(x: -6, y: 37), controlPoint2: CGPoint(x: 20, y: 32))
        path.addCurve(to: CGPoint(x: 32, y: -13),
                      controlPoint1: CGPoint(x: 46, y: 17), controlPoint2: CGPoint(x: 51, y: -13))
        path.addCurve(to: CGPoint(x: -30, y: -13),
                      controlPoint1: CGPoint(x: 17, y: -14), controlPoint2: CGPoint(x: -15, y: -14))
        path.close()
        return path.cgPath
    }()

    private func setupSky() {
        backgroundColor = .clear
        for (band, x) in [0.25, 0.73, 1.2].enumerated() {
            clouds.append(makeCloud(band: band, start: CGFloat(x) * size.width))
            let shape = CAShapeLayer()
            shape.path = Self.cloudPath
            shape.fillColor = FloatoonArt.cloud(darkAppearance).cgColor
            cloudLayer.addSublayer(shape)
            cloudShapes.append(shape)
        }
        drawClouds()
    }

    private func makeCloud(band: Int, start: CGFloat? = nil) -> Cloud {
        let scale = CGFloat.random(in: 0.72...1.35)
        let height = 0.20 + CGFloat(band) * 0.29 + CGFloat.random(in: -0.07...0.07)
        let position = CGPoint(x: start ?? size.width + 55 * scale, y: size.height * height)
        return Cloud(state: SavedCloud(position: position, xScale: Bool.random() ? scale : -scale,
                                       yScale: scale * .random(in: 0.76...1.05),
                                       alpha: .random(in: 0.62...0.92), speed: .random(in: 10...17)))
    }

    private func drawClouds() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for (cloud, shape) in zip(clouds, cloudShapes) {
            let state = cloud.state
            shape.position = CGPoint(x: state.position.x, y: size.height - state.position.y)
            shape.setAffineTransform(CGAffineTransform(scaleX: state.xScale, y: -state.yScale))
            shape.opacity = Float(state.alpha)
        }
        CATransaction.commit()
    }

    func disableStorms() { if charged != nil { endStrike() } }

    var weather = SkyConditions() {
        didSet {
            if !weather.storms { disableStorms() }
            if weather.fall != oldValue.fall { rebuildFall(); syncRain() }
        }
    }
    private let precipitation = CAShapeLayer()
    private var drops: [CGPoint] = []
    private let bolt = CAShapeLayer()
    private let lightningFlash = CAShapeLayer()
    private var nextStormAt: TimeInterval = 0
    private var stormHasEntered = false
    private var doubleFlash = false

    private struct LightningBurst {
        let doubleFlash: Bool
        let first = Double.random(in: 0.09...0.13)
        let gap = Double.random(in: 0.065...0.14)
        let second = Double.random(in: 0.21...0.32)
        var age = 0.0
        var duration: Double { doubleFlash ? first + gap + second : second }

        var intensity: Float {
            let initial = doubleFlash && age < first
            let t = initial || !doubleFlash ? age : age - first - gap
            guard t >= 0 else { return 0 }
            let length = initial ? first : second
            let hold = initial ? 0.035 : 0.055
            let fade = max(0, min(1, (length - t) / (length - hold)))
            return Float(fade * fade)
        }
    }
    private var flashes: LightningBurst?
    private var charged: Int?
    private var stormFill: CGColor {
        UIColor(white: darkAppearance ? 0.33 : 0.72, alpha: 1).cgColor
    }
    private var stormClock = 0.0
    private var shieldedContact = false

    private func rebuildFall() {
        precipitation.removeFromSuperlayer()
        drops.removeAll()
        guard weather.fall != .none else { return }
        let snow = weather.fall == .snow
        precipitation.fillColor = nil
        precipitation.strokeColor = (snow ? UIColor.white : FloatoonArt.ui(darkAppearance ? 0xB6D9F2 : 0x427AA1)).cgColor
        precipitation.opacity = snow ? 0.78 : 0.48
        precipitation.lineCap = .round
        precipitation.lineWidth = snow ? 3.5 : 1.5
        cloudLayer.addSublayer(precipitation)
        drops = (0..<min(180, max(50, Int(size.width / 5)))).map { _ in
            CGPoint(x: .random(in: 0...size.width), y: .random(in: 0...size.height))
        }
    }

    private func endStrike() {
        if let i = charged {
            cloudShapes[i].fillColor = FloatoonArt.cloud(darkAppearance).cgColor
            cloudShapes[i].strokeColor = nil
        }
        bolt.removeFromSuperlayer()
        lightningFlash.removeFromSuperlayer()
        flashes = nil
        charged = nil
        shieldedContact = false
        stormClock = 0
    }

    private func lightningContact() -> Bool {
        guard let i = charged else { return false }
        let cloud = clouds[i].state
        let dx = flight.point.x - cloud.position.x
        let dy = flight.point.y - cloud.position.y
        guard abs(dx) < 46 * abs(cloud.xScale) + Flight.rx,
              abs(dy) < 34 * cloud.yScale + Flight.ry else { return false }
        // Test the balloon perimeter against the actual mirrored cloud silhouette.
        for k in 0...24 {
            let a = CGFloat(k) * .pi / 12
            let x = dx + (k == 24 ? 0 : Flight.rx * cos(a))
            let y = dy + (k == 24 ? 0 : Flight.ry * sin(a))
            if Self.cloudPath.contains(CGPoint(x: x / cloud.xScale, y: y / cloud.yScale)) { return true }
        }
        return false
    }

    private func advanceWeather(_ dt: Double) {
        guard weather.storms || !drops.isEmpty || charged != nil else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        if !drops.isEmpty {
            let snow = weather.fall == .snow
            let path = CGMutablePath()
            for i in drops.indices {
                let factor = 0.7 + Double(i % 7) / 10
                drops[i].y += dt * factor * (snow ? 54 : 335)
                drops[i].x += dt * (snow ? 15 * sin(drops[i].y / 40 + Double(i)) : -62 * factor)
                if drops[i].y > size.height + 12 { drops[i] = CGPoint(x: .random(in: 0...size.width), y: -12) }
                if drops[i].x < 0 { drops[i].x = size.width }
                if drops[i].x > size.width { drops[i].x = 0 }
                path.move(to: drops[i])
                path.addLine(to: CGPoint(x: drops[i].x + (snow ? 0 : 2), y: drops[i].y - (snow ? 0.2 : 11)))
            }
            precipitation.path = path
        }
        if charged == nil && weather.storms {
            guard phase == .flying, elapsedTime() >= nextStormAt else { return }
            // Only assign a storm while the entire cloud is beyond the right edge.
            let candidates = clouds.indices.filter { index in
                let cloud = clouds[index]
                return cloud.respawnIn == nil &&
                    cloud.state.position.x - 50 * abs(cloud.state.xScale) >= size.width
            }
            guard let i = candidates.randomElement() else { return }
            charged = i
            stormHasEntered = false
            doubleFlash = Bool.random()
            stormClock = .random(in: 0.35...1.1)
            let shape = cloudShapes[i]
            shape.fillColor = stormFill
            shape.strokeColor = FloatoonArt.ui(0xB0B5BC).cgColor
            shape.lineWidth = 2.5
            lightningFlash.path = Self.cloudPath
            lightningFlash.fillColor = UIColor.white.cgColor
            lightningFlash.strokeColor = UIColor.white.cgColor
            lightningFlash.lineWidth = 2
            lightningFlash.shadowColor = UIColor.white.cgColor
            lightningFlash.shadowOffset = .zero
            lightningFlash.shadowRadius = 6
            lightningFlash.shadowOpacity = 1
            lightningFlash.opacity = 0
            bolt.opacity = 0
            shape.addSublayer(lightningFlash)
            let path = CGMutablePath()
            path.addLines(between: [CGPoint(x: 1,y: 11), CGPoint(x: -10,y: -4), CGPoint(x: -2,y: -4),
                                    CGPoint(x: -7,y: -25), CGPoint(x: 12,y: -1), CGPoint(x: 4,y: -1), CGPoint(x: 10,y: 11)])
            path.closeSubpath()
            bolt.path = path
            bolt.fillColor = FloatoonArt.ui(0xFFE06A).cgColor
            bolt.strokeColor = FloatoonArt.ui(0x614B38).cgColor
            cloudShapes[i].addSublayer(bolt)
        }
        guard let i = charged else { return }
        cloudShapes[i].opacity = 1
        // Count from the visible edge, not the earlier offscreen selection.
        if !stormHasEntered {
            let cloud = clouds[i].state
            let bounds = Self.cloudPath.boundingBoxOfPath
            let left = min(bounds.minX * cloud.xScale, bounds.maxX * cloud.xScale)
            guard cloud.position.x + left <= size.width else { return }
            stormHasEntered = true
            nextStormAt = elapsedTime() + 90
        }
        guard clouds[i].state.position.x <= size.width else { return }
        stormClock -= dt
        // The cloud remains hazardous even between visible strikes.
        if stormClock <= 0 {
            let burst = LightningBurst(doubleFlash: doubleFlash)
            flashes = burst
            stormClock = burst.duration + .random(in: 1.4...4.2)
        }
        guard var burst = flashes else { return }
        let reduced = UIAccessibility.isReduceMotionEnabled
        let intensity = burst.intensity
        bolt.opacity = reduced ? Float(min(1, max(0, (burst.duration - burst.age) / 0.15))) : intensity
        lightningFlash.opacity = reduced ? 0 : intensity
        if burst.age >= burst.duration {
            flashes = nil
        } else {
            burst.age += dt
            flashes = burst
        }
    }

    private func advanceClouds(by delta: TimeInterval) {
        for index in clouds.indices {
            if let wait = clouds[index].respawnIn {
                clouds[index].respawnIn = wait - delta
                if wait <= delta { clouds[index] = makeCloud(band: index) }
                continue
            }
            let margin = 55 * abs(clouds[index].state.xScale)
            let nextX = clouds[index].state.position.x - clouds[index].state.speed * delta
            clouds[index].state.position.x = max(-margin, nextX)
            if nextX <= -margin {
                if charged == index { endStrike() }
                clouds[index].respawnIn = .random(in: 2...7)
            }
        }
        drawClouds()
    }

    private func startListening() {
        SFSpeechRecognizer.requestAuthorization { status in
            guard status == .authorized else { return }
            AVAudioApplication.requestRecordPermission { granted in
                guard granted else { return }
                DispatchQueue.main.async { [weak self] in
                    self?.beginRecognition()
                }
            }
        }
    }

    private func beginRecognition() {
        guard !captureAudioEngine.isRunning else { return }
        recognitionTask?.cancel()
        recognitionTask = nil

        let audioSession = AVAudioSession.sharedInstance()
        do {
            try audioSession.setCategory(.record, mode: .measurement)
            try audioSession.setActive(true)
        } catch {
            return
        }

        recognitionRequest = SFSpeechAudioBufferRecognitionRequest()
        guard let recognitionRequest else { return }
        recognitionRequest.shouldReportPartialResults = true

        let inputNode = captureAudioEngine.inputNode
        let recordingFormat = inputNode.outputFormat(forBus: 0)
        guard recordingFormat.sampleRate > 0, recordingFormat.channelCount > 0 else {
            try? audioSession.setActive(false)
            return
        }
        inputNode.installTap(onBus: 0, bufferSize: 1024, format: recordingFormat) { [weak self] (buffer: AVAudioPCMBuffer, time: AVAudioTime) in
            recognitionRequest.append(buffer)
            self?.analyzeAmplitude(buffer: buffer)
        }

        captureAudioEngine.prepare()
        do {
            try captureAudioEngine.start()
        } catch {
            inputNode.removeTap(onBus: 0)
            try? audioSession.setActive(false)
            return
        }

        recognitionTask = speechRecognizer?.recognitionTask(with: recognitionRequest) { [weak self] result, error in
            guard error == nil else { return }
            guard let self, let result = result else { return }
            let text = result.bestTranscription.formattedString.lowercased()
            self.handleCommand(text)
        }
    }

    private func analyzeAmplitude(buffer: AVAudioPCMBuffer) {
        guard let channelData = buffer.floatChannelData?[0] else { return }
        let frameLength = vDSP_Length(buffer.frameLength)
        var rms: Float = 0
        vDSP_rmsqv(channelData, 1, &rms, frameLength)
        let db = 20 * log10(max(rms, 0.000_000_1))
        let norm = max(0, min(1, (db + 80) / 80))
        DispatchQueue.main.async { [weak self] in
            self?.loudness = CGFloat(norm)
        }
    }

    private var loudness: CGFloat = 0.2 // 0..1

    private func handleCommand(_ text: String) {
        guard phase == .flying else { return }
        let speed = 300 * max(0.2, min(1.5, loudness * 1.5))
        if text.contains("left") { flight.velocity.dx = -speed }
        if text.contains("right") { flight.velocity.dx = speed }
        if text.contains("up") { flight.velocity.dy = speed }
        if text.contains("down") { flight.velocity.dy = -speed }
    }
}


enum BalloonStyle: String, CaseIterable {
    case lime = "Lime", red = "Red", indigo = "Indigo"
    case stars = "Stars", rainbow = "Rainbow", silver = "Silver", gold = "Gold", galaxy = "Galaxy", transparent = "Transparent"

    static let pointsKey = "Floatoon.collectionPoints"
    static let choiceKey = "Floatoon.balloonStyle"
    var cost: Int {
        switch self {
        case .lime: 0
        case .red: 250
        case .indigo: 750
        case .stars: 1500
        case .rainbow: 3000
        case .silver: 6000
        case .gold: 12000
        case .galaxy: 22000
        case .transparent: 40000
        }
    }

    static var selected: Self {
        let defaults = UserDefaults.standard
        guard let choice = Self(rawValue: defaults.string(forKey: choiceKey) ?? ""),
              defaults.double(forKey: pointsKey) >= Double(choice.cost) else { return .lime }
        return choice
    }

    func color(_ dark: Bool) -> UIColor {
        switch self {
        case .red: FloatoonArt.coral(dark)
        case .transparent: FloatoonArt.ui(dark ? 0xC7E7FB : 0x52759C)
        case .lime: FloatoonArt.ui(dark ? 0xACD962 : 0x86B83F)
        case .indigo: FloatoonArt.indigo(dark)
        case .stars: FloatoonArt.ui(dark ? 0x9981C3 : 0x765698)
        case .rainbow: FloatoonArt.ui(0x7862A1)
        case .silver: FloatoonArt.ui(0x8494AE)
        case .gold: FloatoonArt.ui(0xCD8D35)
        case .galaxy: FloatoonArt.ui(dark ? 0x504B92 : 0x363565)
        }
    }

    private func pattern() {
        func band(_ y: CGFloat, _ height: CGFloat, _ tilt: CGFloat, _ hex: UInt32) {
            let strip = UIBezierPath()
            strip.move(to: CGPoint(x: 0, y: y))
            strip.addLine(to: CGPoint(x: 66, y: y + tilt))
            strip.addLine(to: CGPoint(x: 66, y: y + tilt + height))
            strip.addLine(to: CGPoint(x: 0, y: y + height))
            strip.close()
            FloatoonArt.ui(hex).setFill()
            strip.fill()
        }
        func star(_ x: CGFloat, _ y: CGFloat, _ radius: CGFloat, tips: Int = 5) {
            let path = UIBezierPath()
            for i in 0..<(tips * 2) {
                let angle = CGFloat(i) * .pi / CGFloat(tips) - .pi / 2
                let r = i.isMultiple(of: 2) ? radius : radius * 0.43
                let p = CGPoint(x: x + r * cos(angle), y: y + r * sin(angle))
                if i == 0 { path.move(to: p) } else { path.addLine(to: p) }
            }
            path.close()
            FloatoonArt.ui(0xFFE7A5).setFill()
            path.fill()
        }
        switch self {
        case .stars:
            star(34, 21, 10); star(17, 45, 7); star(50, 39, 8); star(36, 60, 6)
        case .rainbow:
            let colors: [UInt32] = [0xDB6152, 0xE69247, 0xF4CB69, 0x8CB85B, 0x638FC1]
            for (i, color) in colors.enumerated() { band(CGFloat(i * 15), 16, -14, color) }
        case .silver, .gold:
            band(15, 46, -17, self == .gold ? 0xEDB543 : 0xAFBED0)
            band(32, 12, -17, self == .gold ? 0xFFE49A : 0xE4ECF1)
            band(48, 4, -17, self == .gold ? 0xFFCF69 : 0xCED9E5)
        case .galaxy:
            band(51, 19, -41, 0x6355A0)
            band(57, 7, -41, 0x9E80BD)
            star(23, 23, 6, tips: 4); star(46, 50, 7, tips: 4); star(48, 17, 3, tips: 4)
            FloatoonArt.ui(0xFFF9E9).setFill()
            for (x,y) in [(13,35),(32,14),(53,32),(28,59),(23,50),(42,29),(37,67),(32,42)] {
                UIBezierPath(ovalIn: CGRect(x: CGFloat(x), y: CGFloat(y), width: 2, height: 2)).fill()
            }
        default: break
        }
    }

    private static let halos: [Self: UIImage] = {
        var images: [Self: UIImage] = [:]
        for style in [Self.silver, .gold] {
            let tint = style.color(false)
            images[style] = UIGraphicsImageRenderer(size: CGSize(width: 112, height: 126)).image { renderer in
                let context = renderer.cgContext
                context.translateBy(x: 56, y: 63)
                context.scaleBy(x: 56, y: 63)
                let colors = [0.0, 0.44, 0.29, 0.0].map { tint.withAlphaComponent(CGFloat($0)).cgColor }
                guard let fade = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                                            colors: colors as CFArray, locations: [0, 0.57, 0.78, 1]) else { return }
                context.drawRadialGradient(fade, startCenter: .zero, startRadius: 0,
                                           endCenter: .zero, endRadius: 1, options: [])
            }
        }
        return images
    }()

    var halo: UIImage? { Self.halos[self] }

    func image(_ dark: Bool, black: Bool = false) -> UIImage {
        let color = black ? MainScene.Power.black.tint : color(dark)
        return UIGraphicsImageRenderer(size: CGSize(width: 66, height: 88)).image { _ in
            let path = UIBezierPath()
            path.move(to: CGPoint(x: 33, y: 79))
            path.addCurve(to: CGPoint(x: 1, y: 34), controlPoint1: CGPoint(x: 16, y: 76), controlPoint2: CGPoint(x: 1, y: 54))
            path.addCurve(to: CGPoint(x: 65, y: 34), controlPoint1: CGPoint(x: 1, y: -10), controlPoint2: CGPoint(x: 65, y: -10))
            path.addCurve(to: CGPoint(x: 33, y: 79), controlPoint1: CGPoint(x: 65, y: 54), controlPoint2: CGPoint(x: 50, y: 76))
            path.close()
            if black {
                color.setFill()
                path.fill()
                UIColor.darkGray.setStroke()
                path.lineWidth = 2
                path.stroke()
            } else if self == .transparent {
                color.setStroke()
                path.lineWidth = 2
                path.lineJoinStyle = .round
                path.stroke()
            } else {
                color.setFill()
                path.fill()
            }
            UIGraphicsGetCurrentContext()?.saveGState()
            path.addClip()
            pattern()
            UIGraphicsGetCurrentContext()?.restoreGState()
            let highlight = UIBezierPath()
            highlight.move(to: CGPoint(x: 21, y: 12))
            highlight.addQuadCurve(to: CGPoint(x: 12, y: 51), controlPoint: CGPoint(x: 13, y: 28))
            highlight.addQuadCurve(to: CGPoint(x: 21, y: 12), controlPoint: CGPoint(x: 3, y: 25))
            highlight.close()
            UIColor.white.withAlphaComponent(self == .transparent ? 0.85 : 0.23).setFill()
            highlight.fill()
            if black {
                let context = UIGraphicsGetCurrentContext()
                context?.saveGState()
                context?.translateBy(x: 33, y: 35)
                context?.scaleBy(x: 0.7, y: 0.7)
                context?.translateBy(x: -33, y: -35)
                UIColor.white.setFill()
                UIColor.white.setStroke()
                UIBezierPath(ovalIn: CGRect(x: 20, y: 28, width: 26, height: 26)).fill()
                UIBezierPath(roundedRect: CGRect(x: 29, y: 24, width: 8, height: 6), cornerRadius: 1.4).fill()
                let wick = UIBezierPath()
                wick.move(to: CGPoint(x: 33, y: 25))
                wick.addCurve(to: CGPoint(x: 44, y: 19), controlPoint1: CGPoint(x: 34, y: 15),
                              controlPoint2: CGPoint(x: 42, y: 26))
                wick.lineWidth = 2.4
                wick.lineCapStyle = .round
                wick.stroke()
                UIBezierPath(ovalIn: CGRect(x: 43, y: 16, width: 4, height: 4)).fill()
                context?.restoreGState()
            }
            if self == .indigo {
                let base = UIFont.systemFont(ofSize: 12, weight: .heavy)
                let font = UIFont(descriptor: base.fontDescriptor.withDesign(.rounded) ?? base.fontDescriptor, size: 12)
                let attributes: [NSAttributedString.Key: Any] = [
                    .font: font, .foregroundColor: FloatoonArt.ink(!dark)
                ]
                for (line, word) in ["Try", "&", "Get Me"].enumerated() {
                    let text = word as NSString
                    let width = text.size(withAttributes: attributes).width
                    text.draw(at: CGPoint(x: 33 - width / 2, y: 14 + CGFloat(line) * 14),
                              withAttributes: attributes)
                }
            }
            let knot = UIBezierPath()
            knot.move(to: CGPoint(x: 33, y: 76))
            knot.addLine(to: CGPoint(x: 27, y: 86))
            knot.addLine(to: CGPoint(x: 39, y: 86))
            knot.close()
            color.setFill()
            knot.fill()
        }
    }
}
