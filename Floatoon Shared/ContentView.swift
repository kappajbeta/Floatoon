import SwiftUI
import SpriteKit
import Speech

struct GameView: View {
    @State private var scene = GameScene()
    @State private var timerText = "00:00"

    var body: some View {
        ZStack(alignment: .topTrailing) {
            SpriteView(scene: scene)
                .ignoresSafeArea()
            Text(timerText)
                .font(.headline)
                .padding()
                .background(Color.black.opacity(0.5))
                .foregroundColor(.white)
                .cornerRadius(8)
                .padding()
        }
        .onAppear {
            SFSpeechRecognizer.requestAuthorization { authStatus in
                // Handle authorization if needed
            }
            scene.start()
            scene.timerUpdate = { newTime in
                DispatchQueue.main.async {
                    timerText = newTime
                }
            }
        }
        .onDisappear {
            scene.stop()
        }
    }
}

class GameScene: SKScene {
    var timerUpdate: ((String) -> Void)?

    private var timer: Timer?
    private var secondsElapsed = 0

    func start() {
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            guard let self = self else { return }
            self.secondsElapsed += 1
            let minutes = self.secondsElapsed / 60
            let seconds = self.secondsElapsed % 60
            let timeString = String(format: "%02d:%02d", minutes, seconds)
            self.timerUpdate?(timeString)
        }
    }

    func stop() {
        timer?.invalidate()
        timer = nil
    }

    override func didMove(to view: SKView) {
        backgroundColor = .blue
    }
}
