import SpriteKit
import AVFoundation
import Speech
import Accelerate

public protocol BeachBallGameSceneDelegate: AnyObject {
    /// Called every second with the current elapsed time since starting the game
    func beachBallGameScene(_ scene: BeachBallGameScene, didUpdateElapsedTime elapsedTime: TimeInterval)
    /// Called when game over occurs
    func beachBallGameSceneDidGameOver(_ scene: BeachBallGameScene)
}

public class BeachBallGameScene: SKScene, AVAudioRecorderDelegate, SFSpeechRecognizerDelegate {
    
    // MARK: - Public API
    
    public weak var gameDelegate: BeachBallGameSceneDelegate?
    public private(set) var elapsedTime: TimeInterval = 0
    
    public func start() {
        guard !isRunning else { return }
        reset()
        isRunning = true
        lastUpdateTime = 0
        elapsedTime = 0
        runSpawnObstacles()
        startSpeechRecognition()
    }
    
    public func stop() {
        guard isRunning else { return }
        isRunning = false
        removeAllActions()
        stopSpeechRecognition()
    }
    
    public func reset() {
        stop()
        removeAllChildren()
        setupScene()
    }
    
    public override init(size: CGSize) {
        super.init(size: size)
    }

    required init?(coder aDecoder: NSCoder) {
        super.init(coder: aDecoder)
    }
    
    // MARK: - Private properties
    
    private var ball: SKShapeNode!
    private var obstacles = [SKNode]()
    private var lastUpdateTime: TimeInterval = 0
    private var isRunning = false
    
    private let ballRadius: CGFloat = 40
    private let ballCategory: UInt32 = 0x1 << 0
    private let obstacleCategory: UInt32 = 0x1 << 1
    private let edgeCategory: UInt32 = 0x1 << 2
    
    private var captureAudioEngine: AVAudioEngine?
    private var speechRecognizer: SFSpeechRecognizer?
    private var recognitionRequest: SFSpeechAudioBufferRecognitionRequest?
    private var recognitionTask: SFSpeechRecognitionTask?
    
    private let audioSession = AVAudioSession.sharedInstance()
    
    // MARK: - Lifecycle
    
    public override func didMove(to view: SKView) {
        backgroundColor = .white
        physicsWorld.gravity = CGVector(dx: 0, dy: -9.8)
        physicsWorld.contactDelegate = self
        setupScene()
    }
    
    // MARK: - Setup
    
    private func setupScene() {
        // Setup edges with physics bodies
        physicsBody = SKPhysicsBody(edgeLoopFrom: frame)
        physicsBody?.categoryBitMask = edgeCategory
        physicsBody?.contactTestBitMask = ballCategory
        
        // Remove any previous ball and obstacles
        ball?.removeFromParent()
        obstacles.forEach { $0.removeFromParent() }
        obstacles.removeAll()
        
        // Create the ball node
        ball = SKShapeNode(circleOfRadius: ballRadius)
        ball.fillColor = .systemOrange
        ball.strokeColor = .black
        ball.lineWidth = 3
        ball.position = CGPoint(x: frame.midX, y: frame.midY + 100)
        ball.name = "ball"
        
        ball.physicsBody = SKPhysicsBody(circleOfRadius: ballRadius)
        ball.physicsBody?.categoryBitMask = ballCategory
        ball.physicsBody?.collisionBitMask = obstacleCategory | edgeCategory
        ball.physicsBody?.contactTestBitMask = obstacleCategory | edgeCategory
        ball.physicsBody?.restitution = 0.75
        ball.physicsBody?.friction = 0.3
        ball.physicsBody?.linearDamping = 0.2
        ball.physicsBody?.angularDamping = 0.5
        ball.physicsBody?.allowsRotation = true
        ball.physicsBody?.mass = 0.5
        
        addChild(ball)
    }
    
    // MARK: - Obstacles
    
    private func runSpawnObstacles() {
        let spawn = SKAction.run { [weak self] in self?.spawnObstacle() }
        let wait = SKAction.wait(forDuration: 2, withRange: 1)
        let sequence = SKAction.sequence([spawn, wait])
        run(SKAction.repeatForever(sequence), withKey: "spawnObstacles")
    }
    
    private func spawnObstacle() {
        guard isRunning else { return }
        let width: CGFloat = CGFloat.random(in: 30...70)
        let height: CGFloat = CGFloat.random(in: 20...80)
        let obstacle = SKShapeNode(rectOf: CGSize(width: width, height: height), cornerRadius: 6)
        obstacle.fillColor = .systemBlue
        obstacle.strokeColor = .black
        obstacle.lineWidth = 2
        let posX = CGFloat.random(in: frame.minX + width/2 + 10 ... frame.maxX - width/2 - 10)
        obstacle.position = CGPoint(x: posX, y: frame.maxY + height)
        obstacle.name = "obstacle"
        
        obstacle.physicsBody = SKPhysicsBody(rectangleOf: CGSize(width: width, height: height))
        obstacle.physicsBody?.isDynamic = false
        obstacle.physicsBody?.categoryBitMask = obstacleCategory
        obstacle.physicsBody?.contactTestBitMask = ballCategory
        obstacle.physicsBody?.collisionBitMask = ballCategory
        
        addChild(obstacle)
        obstacles.append(obstacle)
        
        let moveDown = SKAction.moveBy(x: 0, y: -frame.height - height*2, duration: 8)
        let remove = SKAction.run { [weak self, weak obstacle] in
            if let obstacle = obstacle, let self = self {
                obstacle.removeFromParent()
                self.obstacles.removeAll { $0 == obstacle }
            }
        }
        obstacle.run(SKAction.sequence([moveDown, remove]))
    }
    
    // MARK: - Touch Handling
    
    public override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard isRunning, let touch = touches.first else { return }
        let location = touch.location(in: self)
        applyImpulse(forTouchLocation: location)
    }
    
    private func applyImpulse(forTouchLocation location: CGPoint, scaleBy amplitude: Float = 1.0) {
        guard let ball = ball, let ballPhysics = ball.physicsBody else { return }
        
        let ballPos = ball.position
        
        let dx = ballPos.x - location.x
        let dy = ballPos.y - location.y
        
        var impulseX: CGFloat = 0
        var impulseY: CGFloat = 0
        
        // Apply impulse based on horizontal relative touch position
        if location.y < ballPos.y {
            // If touch below ball, add upward impulse always
            impulseY = 120
        }
        impulseX = dx * 4.5
        
        let impulse = CGVector(dx: impulseX * CGFloat(amplitude), dy: impulseY * CGFloat(amplitude))
        ballPhysics.applyImpulse(impulse)
    }
    
    // MARK: - Update loop
    
    public override func update(_ currentTime: TimeInterval) {
        guard isRunning else { return }
        
        if lastUpdateTime == 0 {
            lastUpdateTime = currentTime
            return
        }
        
        let delta = currentTime - lastUpdateTime
        
        if delta >= 1 {
            elapsedTime += delta
            lastUpdateTime = currentTime
            gameDelegate?.beachBallGameScene(self, didUpdateElapsedTime: elapsedTime)
            NotificationCenter.default.post(name: .beachBallGameElapsedTimeUpdated, object: self, userInfo: ["elapsedTime": elapsedTime])
        }
        
        // Bounce logic on edges except bottom
        
        guard let ballPhysics = ball.physicsBody else { return }
        let pos = ball.position
        
        // Bounce off left wall
        if pos.x - ballRadius <= frame.minX && ballPhysics.velocity.dx < 0 {
            ballPhysics.velocity.dx = -ballPhysics.velocity.dx * 0.8
            ball.position.x = frame.minX + ballRadius
        }
        // Bounce off right wall
        if pos.x + ballRadius >= frame.maxX && ballPhysics.velocity.dx > 0 {
            ballPhysics.velocity.dx = -ballPhysics.velocity.dx * 0.8
            ball.position.x = frame.maxX - ballRadius
        }
        // Bounce off top wall
        if pos.y + ballRadius >= frame.maxY && ballPhysics.velocity.dy > 0 {
            ballPhysics.velocity.dy = -ballPhysics.velocity.dy * 0.8
            ball.position.y = frame.maxY - ballRadius
        }
        
        // Check bottom touch game over
        if pos.y - ballRadius <= frame.minY {
            gameOver()
        }
    }
    
    private func gameOver() {
        guard isRunning else { return }
        isRunning = false
        removeAction(forKey: "spawnObstacles")
        gameDelegate?.beachBallGameSceneDidGameOver(self)
        NotificationCenter.default.post(name: .beachBallGameOver, object: self)
    }
    
    // MARK: - Speech Recognition & Audio Input
    
    private func startSpeechRecognition() {
        SFSpeechRecognizer.requestAuthorization { [weak self] authStatus in
            DispatchQueue.main.async {
                if authStatus == .authorized {
                    self?.configureAudioSessionAndRecognizer()
                }
            }
        }
    }
    
    private func configureAudioSessionAndRecognizer() {
        speechRecognizer = SFSpeechRecognizer(locale: Locale(identifier: "en-US"))
        speechRecognizer?.delegate = self
        
        recognitionRequest = SFSpeechAudioBufferRecognitionRequest()
        recognitionRequest?.shouldReportPartialResults = true
        
        captureAudioEngine = AVAudioEngine()
        
        guard let audioEngine = captureAudioEngine,
              let recognitionRequest = recognitionRequest,
              let speechRecognizer = speechRecognizer,
              speechRecognizer.isAvailable else {
            stopSpeechRecognition()
            return
        }
        
        let inputNode = audioEngine.inputNode
        
        let recordingFormat = inputNode.outputFormat(forBus: 0)
        inputNode.installTap(onBus: 0, bufferSize: 1024, format: recordingFormat) { [weak self] buffer, _ in
            self?.recognitionRequest?.append(buffer)
            self?.processAudioBuffer(buffer)
        }
        
        audioEngine.prepare()
        
        do {
            try audioSession.setCategory(.record, mode: .measurement, options: .duckOthers)
            try audioSession.setActive(true, options: .notifyOthersOnDeactivation)
            try audioEngine.start()
        } catch {
            stopSpeechRecognition()
            return
        }
        
        recognitionTask = speechRecognizer.recognitionTask(with: recognitionRequest) { [weak self] result, error in
            guard let self = self else { return }
            if let result = result {
                let bestString = result.bestTranscription.formattedString.lowercased()
                self.handleSpeechRecognition(text: bestString)
            }
            if error != nil || (result?.isFinal ?? false) {
                self.stopSpeechRecognition()
            }
        }
    }
    
    private func stopSpeechRecognition() {
        recognitionTask?.cancel()
        recognitionTask = nil
        recognitionRequest?.endAudio()
        recognitionRequest = nil
        
        captureAudioEngine?.inputNode.removeTap(onBus: 0)
        captureAudioEngine?.stop()
        captureAudioEngine = nil
        try? audioSession.setActive(false)
    }
    
    private func handleSpeechRecognition(text: String) {
        guard isRunning else { return }
        // Check if last word is left/right/up
        let words = text.components(separatedBy: " ")
        guard let lastWord = words.last else { return }
        var impulseVector = CGVector.zero
        
        switch lastWord {
        case "left":
            impulseVector = CGVector(dx: 150, dy: 100)
        case "right":
            impulseVector = CGVector(dx: -150, dy: 100)
        case "up":
            impulseVector = CGVector(dx: 0, dy: 180)
        default:
            return
        }
        
        // Use average amplitude of last audio buffer is scaled by amplitude factor (0.5 to 1.5)
        if let amplitude = lastAmplitude {
            let scale = CGFloat(0.5 + amplitude * 1.5)
            let scaledImpulse = CGVector(dx: impulseVector.dx * scale, dy: impulseVector.dy * scale)
            ball.physicsBody?.applyImpulse(scaledImpulse)
        } else {
            ball.physicsBody?.applyImpulse(impulseVector)
        }
    }
    
    private var lastAmplitude: Float? = nil
    
    private func processAudioBuffer(_ buffer: AVAudioPCMBuffer) {
        guard let channelData = buffer.floatChannelData?[0] else { return }
        let frameLength = vDSP_Length(buffer.frameLength)
        var rms: Float = 0
        vDSP_rmsqv(channelData, 1, &rms, frameLength)
        lastAmplitude = rms
    }
}

extension BeachBallGameScene: SKPhysicsContactDelegate {
    public func didBegin(_ contact: SKPhysicsContact) {
        let bodies = [contact.bodyA, contact.bodyB]
        let ballBody = bodies.first { $0.categoryBitMask == ballCategory }
        let otherBody = bodies.first { $0.categoryBitMask != ballCategory }
        
        if let ballBody = ballBody, let otherBody = otherBody {
            if otherBody.categoryBitMask == obstacleCategory {
                // Optional: Could add bounce or sound effect here if desired
            } else if otherBody.categoryBitMask == edgeCategory {
                // Check if bottom edge contacted
                if ball.position.y - ballRadius <= frame.minY + 1 {
                    gameOver()
                }
            }
        }
    }
}

public extension Notification.Name {
    static let beachBallGameElapsedTimeUpdated = Notification.Name("BeachBallGameElapsedTimeUpdated")
    static let beachBallGameOver = Notification.Name("BeachBallGameOver")
}
